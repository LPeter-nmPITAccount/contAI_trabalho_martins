import express from "express";
import { fileURLToPath } from "url";
import path from "path";
import dotenv from "dotenv";
import Groq from "groq-sdk";
import pg from "pg";
import { PERSONA, CONHECIMENTO, REGRAS } from "./persona.js";

const { Pool } = pg;

dotenv.config({ quiet: true });

const diretorioAtual = path.dirname(fileURLToPath(import.meta.url));


/* =====================================================================
   CONFIGURAÇÕES
   =====================================================================
*/

const porta = process.env.PORT || 3000;
const modelo = process.env.GROQ_MODEL || "openai/gpt-oss-120b";

const maxCaracteresMensagem = 500;
const maxItensHistorico = 30;
const maxSessoes = 500;
const limiteRequisicoesPorMinuto = 20;

if (!process.env.GROQ_API_KEY) {
  console.warn(
    "\n⚠️  GROQ_API_KEY não encontrada!\n" +
      "   Copie .env.example para .env e cole sua chave (https://console.groq.com/keys).\n"
  );
}

if (!process.env.DATABASE_URL) {
  console.warn(
    "\n⚠️  DATABASE_URL não encontrada!\n" +
      "   Copie .env.example para .env e cole a string de conexão do Supabase.\n"
  );
}

const groq = new Groq({ apiKey: process.env.GROQ_API_KEY || "sem-chave" });

// Pool de conexões com o Postgres (Supabase). Uma "pool" reaproveita conexões
// já abertas em vez de abrir uma nova a cada requisição, que é lento.
// O Supabase exige conexão criptografada (SSL); rejectUnauthorized: false
// aceita o certificado dele sem exigir a cadeia de certificação completa --
// comum em projetos pequenos, mas vale saber que é uma simplificação.
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: { rejectUnauthorized: false },
});

// Sem isso, um erro de rede num cliente ocioso da pool derruba o processo
// inteiro (é o comportamento padrão do node-postgres).
pool.on("error", (erro) => {
  console.error("❌ Erro inesperado na pool do Postgres:", erro.message);
});

const app = express();
app.use(express.json({ limit: "20kb" }));
app.use(express.static(path.join(diretorioAtual, "public")));


/* =====================================================================
   INSTRUÇÃO DE SISTEMA (persona da Taí) */

const instrucaoDeSistema = `
Você é ${PERSONA.nome}, atendente virtual do ${PERSONA.empresa} (${PERSONA.ramo}).
Seu objetivo: ${PERSONA.objetivo}.
Seu tom: ${PERSONA.tom}

=== CONHECIMENTO DO CONTAÍ ===
${CONHECIMENTO}

=== REGRAS ===
${REGRAS.map((regra, i) => `${i + 1}. ${regra}`).join("\n")}

Escreva em texto simples, sem markdown (não use **, # ou tabelas).
`;


/* =====================================================================
   FUNÇÕES DE APOIO
   =====================================================================
*/

const normalizarEmail = (email) => email.trim().toLowerCase();

/**
 * Acha o interessado pelo e-mail ou, se não existir, cria um novo.
 * Nunca sobrescreve o nome de quem já está cadastrado (achar-ou-criar, não
 * achar-ou-atualizar) -- é só assim que dá pra usar ON CONFLICT (email) e
 * continuar sabendo o id da linha, exista ela antes ou não.
 *
 * Sem e-mail (contato só com telefone, vindo do chat), não tem como
 * identificar se a pessoa já existe -- telefone não é UNIQUE no banco --
 * então cada contato sem e-mail cria um interessado novo.
 */
async function acharOuCriarInteressado(cliente, { nome, email, telefone }) {
  if (email) {
    await cliente.query(
      `INSERT INTO interessado (nome, email, telefone)
       VALUES ($1, $2, $3)
       ON CONFLICT (email) DO NOTHING`,
      [nome, email, telefone || null]
    );

    const { rows } = await cliente.query(
      "SELECT id_interessado FROM interessado WHERE email = $1",
      [email]
    );
    return rows[0].id_interessado;
  }

  const { rows } = await cliente.query(
    `INSERT INTO interessado (nome, telefone) VALUES ($1, $2)
     RETURNING id_interessado`,
    [nome, telefone]
  );
  return rows[0].id_interessado;
}

const acessos = new Map();

function limitarRequisicoes(requisicao, resposta, proximo) {
  const agora = Date.now();
  const ip = requisicao.ip || "desconhecido";

  const recentes = (acessos.get(ip) || []).filter((t) => agora - t < 60_000);

  if (recentes.length >= limiteRequisicoesPorMinuto) {
    return resposta
      .status(429)
      .json({ erro: "Muitas mensagens em pouco tempo. Aguarde um instante." });
  }

  recentes.push(agora);
  acessos.set(ip, recentes);
  proximo();
}

const historicos = new Map();

function pegarHistorico(sessionId) {
  if (!historicos.has(sessionId)) {
    if (historicos.size >= maxSessoes) {
      historicos.delete(historicos.keys().next().value);
    }
    historicos.set(sessionId, []);
  }
  return historicos.get(sessionId);
}

function aparar(historico) {
  while (historico.length > maxItensHistorico) {
    historico.shift();
  }
  while (
    historico.length &&
    !(historico[0].role === "user" && historico[0].content)
  ) {
    historico.shift();
  }
}

const textoLimpo = (valor, max) =>
  typeof valor === "string" ? valor.trim().slice(0, max) : "";


/* =====================================================================
   FERRAMENTA DA IA: registrar_interesse
   =====================================================================
*/

const ferramentas = [
  {
    type: "function",
    function: {
      name: "registrar_interesse",
      description:
        "Registra o interesse de um visitante em entrar na lista de espera do beta do Contaí, quando ele já informou nome e um contato (WhatsApp ou e-mail).",
      parameters: {
        type: "object",
        properties: {
          nome: { type: "string", description: "Nome do visitante." },
          contato: { type: "string", description: "WhatsApp ou e-mail do visitante." },
        },
        required: ["nome", "contato"],
      },
    },
  },
];

async function executarFerramenta(nome, argumentos) {
  if (nome === "registrar_interesse") {
    const { nome: nomeVisitante, contato } = argumentos || {};

    const nomeLimpo = textoLimpo(nomeVisitante, 120);
    const contatoLimpo = textoLimpo(contato, 120);

    if (!nomeLimpo || !contatoLimpo) {
      return { sucesso: false, aviso: "Faltam nome e contato." };
    }

    // o contato do chat pode ser e-mail ou WhatsApp -- decide pelo formato
    const ehEmail = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(contatoLimpo);
    const email = ehEmail ? normalizarEmail(contatoLimpo) : null;
    const telefone = ehEmail ? null : contatoLimpo;

    const cliente = await pool.connect();
    try {
      await cliente.query("BEGIN");

      const idInteressado = await acharOuCriarInteressado(cliente, {
        nome: nomeLimpo,
        email,
        telefone,
      });

      const { rows: linhasAssunto } = await cliente.query(
        "SELECT id_assunto FROM assunto WHERE descricao = 'Entrar na lista de espera'"
      );

      await cliente.query(
        `INSERT INTO contato (origem, consentimento, id_interessado, id_assunto)
         VALUES ('chat', true, $1, $2)`,
        [idInteressado, linhasAssunto[0].id_assunto]
      );

      await cliente.query("COMMIT");
    } catch (erro) {
      await cliente.query("ROLLBACK");
      console.error("❌ Erro ao registrar interesse pelo chat:", erro.message);
      return { sucesso: false, aviso: "Não consegui registrar agora, pode tentar de novo?" };
    } finally {
      cliente.release();
    }

    console.log("📥 Novo interesse registrado no banco (origem: chat)");
    return { sucesso: true };
  }

  return { sucesso: false, aviso: `Ferramenta inexistente: ${nome}` };
}


/* =====================================================================
   ROTA DO CHAT: POST /api/chat
   =====================================================================
*/

app.post("/api/chat", limitarRequisicoes, async (requisicao, resposta) => {
  const mensagem = textoLimpo(requisicao.body?.mensagem, maxCaracteresMensagem);
  const sessionId = textoLimpo(requisicao.body?.sessionId, 64) || "anonimo";

  if (!mensagem) {
    return resposta.status(400).json({ erro: "Mensagem vazia." });
  }

  if (!process.env.GROQ_API_KEY) {
    return resposta
      .status(500)
      .json({ erro: "A chave da Groq não está configurada no .env." });
  }

  const historico = pegarHistorico(sessionId);
  const tamanhoAntes = historico.length;
  historico.push({ role: "user", content: mensagem });

  try {
    let textoFinal = "";

    for (let volta = 1; volta <= 3; volta++) {
      const respostaIA = await groq.chat.completions.create({
        model: modelo,
        messages: [{ role: "system", content: instrucaoDeSistema }, ...historico],
        tools: ferramentas,
        tool_choice: "auto",
      });

      const mensagemResposta = respostaIA.choices?.[0]?.message;
      const chamadas = mensagemResposta?.tool_calls;

      if (!chamadas || chamadas.length === 0) {
        textoFinal = mensagemResposta?.content ?? "";
        historico.push({ role: "assistant", content: textoFinal });
        break;
      }

      historico.push(mensagemResposta);

      for (const chamada of chamadas) {
        const argumentos = JSON.parse(chamada.function.arguments || "{}");
        const resultado = await executarFerramenta(chamada.function.name, argumentos);

        historico.push({
          role: "tool",
          tool_call_id: chamada.id,
          content: JSON.stringify(resultado),
        });
      }
    }

    aparar(historico);

    return resposta.json({
      resposta: textoFinal || "Desculpe, não consegui responder agora. Pode repetir?",
    });
  } catch (erro) {
    console.error("❌ Erro ao falar com a Groq:", erro);
    historico.length = tamanhoAntes;

    return resposta
      .status(500)
      .json({ erro: "Não consegui falar com a IA agora. Tente novamente." });
  }
});


/* =====================================================================
   ROTA DO FORMULÁRIO: POST /api/contato
   =====================================================================
*/

const assuntos = [
  "Entrar na lista de espera",
  "Dúvida",
  "Sugestão",
  "Problema técnico",
  "Outro",
];

app.post("/api/contato", limitarRequisicoes, async (requisicao, resposta) => {
  const nome = textoLimpo(requisicao.body?.nome, 120);
  const email = normalizarEmail(textoLimpo(requisicao.body?.email, 160));
  const assunto = textoLimpo(requisicao.body?.assunto, 60);
  const mensagem = textoLimpo(requisicao.body?.mensagem, 1000);
  const consentimento = requisicao.body?.consentimento === true;
  const planoEscolhido = textoLimpo(requisicao.body?.plano, 40); // opcional

  const erros = {};

  if (nome.length < 3) erros.nome = "Informe seu nome completo.";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) erros.email = "Informe um e-mail válido.";
  if (!assuntos.includes(assunto)) erros.assunto = "Selecione um assunto.";
  if (mensagem.length < 10) erros.mensagem = "Escreva ao menos 10 caracteres.";
  if (!consentimento) erros.consentimento = "É preciso concordar para enviar.";

  if (Object.keys(erros).length) {
    return resposta.status(400).json({ erro: "Dados inválidos.", campos: erros });
  }

  const cliente = await pool.connect();
  try {
    await cliente.query("BEGIN");

    const idInteressado = await acharOuCriarInteressado(cliente, { nome, email });

    const { rows: linhasAssunto } = await cliente.query(
      "SELECT id_assunto FROM assunto WHERE descricao = $1",
      [assunto]
    );

    await cliente.query(
      `INSERT INTO contato (mensagem, origem, consentimento, id_interessado, id_assunto)
       VALUES ($1, 'formulario', $2, $3, $4)`,
      [mensagem, consentimento, idInteressado, linhasAssunto[0].id_assunto]
    );

    if (planoEscolhido) {
      const { rows: linhasPlano } = await cliente.query(
        "SELECT id_plano FROM plano WHERE nome = $1",
        [planoEscolhido]
      );

      if (linhasPlano[0]) {
        await cliente.query(
          `INSERT INTO interessado_plano (id_interessado, id_plano)
           VALUES ($1, $2)
           ON CONFLICT (id_interessado, id_plano) DO NOTHING`,
          [idInteressado, linhasPlano[0].id_plano]
        );
      }
    }

    await cliente.query("COMMIT");
  } catch (erro) {
    await cliente.query("ROLLBACK");
    console.error("❌ Erro ao gravar contato:", erro.message);
    return resposta.status(500).json({ erro: "Não foi possível enviar agora. Tente novamente." });
  } finally {
    cliente.release();
  }

  console.log("📨 Novo contato registrado no banco (origem: formulario)");

  return resposta.json({ ok: true });
});


/* =====================================================================
   ROTA DOS PLANOS: GET /api/planos
   =====================================================================
*/

app.get("/api/planos", async (requisicao, resposta) => {
  try {
    const { rows } = await pool.query(`
      SELECT
        p.id_plano,
        p.nome,
        p.preco,
        p.periodicidade,
        p.destaque,
        r.descricao AS recurso
      FROM plano p
      JOIN plano_recurso pr ON pr.id_plano = p.id_plano
      JOIN recurso r ON r.id_recurso = pr.id_recurso
      ORDER BY p.id_plano, r.id_recurso
    `);

    // a consulta devolve uma linha por (plano, recurso); agrupa em memória
    // pra virar uma lista de planos, cada um com sua lista de recursos
    const planos = [];
    for (const linha of rows) {
      let plano = planos.find((p) => p.id_plano === linha.id_plano);
      if (!plano) {
        plano = {
          id_plano: linha.id_plano,
          nome: linha.nome,
          preco: Number(linha.preco),
          periodicidade: linha.periodicidade,
          destaque: linha.destaque,
          recursos: [],
        };
        planos.push(plano);
      }
      plano.recursos.push(linha.recurso);
    }

    return resposta.json(planos);
  } catch (erro) {
    console.error("❌ Erro ao buscar planos:", erro.message);
    return resposta.status(500).json({ erro: "Não foi possível carregar os planos agora." });
  }
});


/* =====================================================================
   LIGAR O SERVIDOR */

app.listen(porta, () => {
  console.log("Servidor rodando...");
  console.log(`Acesse http://localhost:${porta}`);
  console.log(`Atendente virtual: ${PERSONA.nome} (modelo ${modelo})`);
});