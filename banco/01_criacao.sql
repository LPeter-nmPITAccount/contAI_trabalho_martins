-- ============================================================================
-- Contaí — criação do banco (AV3 Banco de Dados)
-- Ordem de criação respeita as dependências de chave estrangeira:
-- assunto, interessado, plano, recurso -> contato -> interessado_plano, plano_recurso
-- Script pensado para rodar uma única vez, em banco vazio (Supabase / PostgreSQL).
-- ============================================================================


-- ----------------------------------------------------------------------------
-- assunto: opções fixas do select do formulário (ex.: "Dúvida", "Sugestão")
-- ----------------------------------------------------------------------------
CREATE TABLE assunto (
    id_assunto SERIAL PRIMARY KEY,
    descricao  VARCHAR(60) NOT NULL UNIQUE
);


-- ----------------------------------------------------------------------------
-- interessado: a pessoa (nome, e-mail, telefone). Uma linha por pessoa, mesmo
-- que ela mande vários contatos — é isso que normaliza a tabela contato.
-- ----------------------------------------------------------------------------
CREATE TABLE interessado (
    id_interessado SERIAL PRIMARY KEY,
    nome           VARCHAR(120) NOT NULL,
    email          VARCHAR(160) UNIQUE,
    telefone       VARCHAR(20),
    data_cadastro  TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- precisa vir pelo menos um jeito de contato: e-mail (formulário) ou
    -- telefone (chat da Taí). Nenhum dos dois é NOT NULL sozinho porque cada
    -- origem só garante um dos dois.
    CONSTRAINT interessado_tem_contato CHECK (email IS NOT NULL OR telefone IS NOT NULL)
);


-- ----------------------------------------------------------------------------
-- plano: os cards de plano exibidos no site (Pro, Anual...)
-- ----------------------------------------------------------------------------
CREATE TABLE plano (
    id_plano      SERIAL PRIMARY KEY,
    nome          VARCHAR(40) NOT NULL UNIQUE,
    preco         NUMERIC(8,2) NOT NULL CHECK (preco >= 0),
    periodicidade VARCHAR(10) NOT NULL CHECK (periodicidade IN ('mensal', 'anual')),
    destaque      BOOLEAN NOT NULL DEFAULT false
);


-- ----------------------------------------------------------------------------
-- recurso: itens da lista de cada card de plano (ex.: "Alerta do limite do MEI")
-- ----------------------------------------------------------------------------
CREATE TABLE recurso (
    id_recurso SERIAL PRIMARY KEY,
    descricao  VARCHAR(120) NOT NULL UNIQUE
);


-- ----------------------------------------------------------------------------
-- contato: cada recado enviado (1 interessado -> N contatos).
-- ----------------------------------------------------------------------------
CREATE TABLE contato (
    id_contato      SERIAL PRIMARY KEY,
    mensagem        VARCHAR(1000),
    origem          VARCHAR(10) NOT NULL CHECK (origem IN ('formulario', 'chat')),
    consentimento   BOOLEAN NOT NULL,
    data_envio      TIMESTAMPTZ NOT NULL DEFAULT now(),

    id_interessado  INTEGER NOT NULL
        REFERENCES interessado (id_interessado) ON DELETE CASCADE,
    -- apagar o interessado (pedido de exclusão, LGPD) apaga junto os recados dele

    id_assunto      INTEGER NOT NULL
        REFERENCES assunto (id_assunto) ON DELETE RESTRICT
    -- não deixa apagar um assunto que já tem contato associado
);


-- ----------------------------------------------------------------------------
-- interessado_plano: associativa N:N (quem se interessou por qual plano)
-- ----------------------------------------------------------------------------
CREATE TABLE interessado_plano (
    id_interessado  INTEGER NOT NULL
        REFERENCES interessado (id_interessado) ON DELETE CASCADE,
    id_plano        INTEGER NOT NULL
        REFERENCES plano (id_plano) ON DELETE CASCADE,
    data_interesse  TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (id_interessado, id_plano)
);


-- ----------------------------------------------------------------------------
-- plano_recurso: associativa N:N (quais recursos cada plano inclui)
-- ----------------------------------------------------------------------------
CREATE TABLE plano_recurso (
    id_plano   INTEGER NOT NULL
        REFERENCES plano (id_plano) ON DELETE CASCADE,
    id_recurso INTEGER NOT NULL
        REFERENCES recurso (id_recurso) ON DELETE CASCADE,

    PRIMARY KEY (id_plano, id_recurso)
);
