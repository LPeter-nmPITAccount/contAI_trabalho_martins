-- ============================================================================
-- Contaí — carga de dados (AV3 Banco de Dados)
-- Dados reais do site (assuntos e planos) + dados FICTÍCIOS de teste
-- (interessados com e-mail @exemplo.com), para dar massa às consultas do
-- 03_consultas.sql. Rodar depois do 01_criacao.sql, em banco vazio.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- assunto: as 5 opções reais do select do formulário
-- ----------------------------------------------------------------------------
INSERT INTO assunto (descricao) VALUES
    ('Entrar na lista de espera'),
    ('Dúvida'),
    ('Sugestão'),
    ('Problema técnico'),
    ('Outro');


-- ----------------------------------------------------------------------------
-- plano: os dois planos exibidos no site (valores do beta, a validar)
-- ----------------------------------------------------------------------------
INSERT INTO plano (nome, preco, periodicidade, destaque) VALUES
    ('Pro',   19.90,  'mensal', true),
    ('Anual', 199.00, 'anual',  false);


-- ----------------------------------------------------------------------------
-- recurso: itens listados nos cards de plano
-- ----------------------------------------------------------------------------
INSERT INTO recurso (descricao) VALUES
    ('Registro por texto, áudio e foto'),
    ('Separação pessoal × profissional'),
    ('Importação de extratos (PDF, CSV, OFX)'),
    ('Alerta do limite do MEI'),
    ('Lembretes e resumo semanal'),
    ('Fechamento mensal em PDF');

-- o plano Anual inclui "tudo do Pro" -> os dois planos ligam aos mesmos 6
-- recursos. Um CROSS JOIN resolve isso em uma linha só, sem repetir os ids
-- na mão.
INSERT INTO plano_recurso (id_plano, id_recurso)
SELECT p.id_plano, r.id_recurso
FROM plano p
CROSS JOIN recurso r;


-- ----------------------------------------------------------------------------
-- interessado: pessoas FICTÍCIAS de teste (nunca dados reais aqui)
-- ----------------------------------------------------------------------------
INSERT INTO interessado (nome, email, telefone) VALUES
    ('Ana Paula Souza',    'ana.souza@exemplo.com',    NULL),
    ('Bruno Costa',        NULL,                       '11999990001'),
    ('Carla Mendes',       'carla.mendes@exemplo.com', '11999990002'),
    ('Diego Fernandes',    'diego.fernandes@exemplo.com', NULL),
    ('Elaine Torres',      NULL,                       '11999990003');


-- ----------------------------------------------------------------------------
-- contato: recados fictícios, misturando origem (formulario/chat), assunto e
-- datas, pra dar o que consultar em 03_consultas.sql.
--
-- Busca o id_interessado e o id_assunto pelo texto (email/telefone/descricao)
-- em vez de "chutar" o número do id -- assim o script não depende da ordem
-- exata em que o PostgreSQL numerou as linhas acima.
-- ----------------------------------------------------------------------------

-- Ana Paula: 2 contatos pelo formulário (vira exemplo de "mais de um contato")
INSERT INTO contato (mensagem, origem, consentimento, data_envio, id_interessado, id_assunto)
VALUES (
    'Gostaria de saber se o Contaí funciona para quem é autônomo liberal.',
    'formulario', true, '2026-11-10 09:15-03',
    (SELECT id_interessado FROM interessado WHERE email = 'ana.souza@exemplo.com'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Dúvida')
), (
    'Quero entrar na lista de espera do beta.',
    'formulario', true, '2026-11-15 14:30-03',
    (SELECT id_interessado FROM interessado WHERE email = 'ana.souza@exemplo.com'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Entrar na lista de espera')
);

-- Bruno Costa: 1 contato pelo chat da Taí (sem e-mail, só telefone)
INSERT INTO contato (mensagem, origem, consentimento, data_envio, id_interessado, id_assunto)
VALUES (
    NULL, 'chat', true, '2026-11-11 19:40-03',
    (SELECT id_interessado FROM interessado WHERE telefone = '11999990001'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Entrar na lista de espera')
);

-- Carla Mendes: 1 contato pelo formulário + 1 pelo chat (as duas origens)
INSERT INTO contato (mensagem, origem, consentimento, data_envio, id_interessado, id_assunto)
VALUES (
    'Seria legal ter alerta por e-mail também, não só no WhatsApp.',
    'formulario', true, '2026-11-12 10:05-03',
    (SELECT id_interessado FROM interessado WHERE email = 'carla.mendes@exemplo.com'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Sugestão')
), (
    NULL, 'chat', true, '2026-11-12 20:50-03',
    (SELECT id_interessado FROM interessado WHERE email = 'carla.mendes@exemplo.com'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Entrar na lista de espera')
);

-- Diego Fernandes: 1 contato pelo formulário, sem interesse em nenhum plano
-- (demonstra a participação parcial de interessado em "tem interesse")
INSERT INTO contato (mensagem, origem, consentimento, data_envio, id_interessado, id_assunto)
VALUES (
    'O menu não abre no celular, testei no Android.',
    'formulario', true, '2026-11-13 08:20-03',
    (SELECT id_interessado FROM interessado WHERE email = 'diego.fernandes@exemplo.com'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Problema técnico')
);

-- Elaine Torres: 1 contato pelo chat
INSERT INTO contato (mensagem, origem, consentimento, data_envio, id_interessado, id_assunto)
VALUES (
    NULL, 'chat', true, '2026-11-15 14:45-03',
    (SELECT id_interessado FROM interessado WHERE telefone = '11999990003'),
    (SELECT id_assunto FROM assunto WHERE descricao = 'Entrar na lista de espera')
);


-- ----------------------------------------------------------------------------
-- interessado_plano: interesses variados nos dois planos (Diego fica de fora
-- de propósito, pra mostrar que "tem interesse" é participação parcial)
-- ----------------------------------------------------------------------------
INSERT INTO interessado_plano (id_interessado, id_plano)
VALUES
    ((SELECT id_interessado FROM interessado WHERE email = 'ana.souza@exemplo.com'),
     (SELECT id_plano FROM plano WHERE nome = 'Pro')),

    ((SELECT id_interessado FROM interessado WHERE telefone = '11999990001'),
     (SELECT id_plano FROM plano WHERE nome = 'Anual')),

    ((SELECT id_interessado FROM interessado WHERE email = 'carla.mendes@exemplo.com'),
     (SELECT id_plano FROM plano WHERE nome = 'Pro')),

    ((SELECT id_interessado FROM interessado WHERE email = 'carla.mendes@exemplo.com'),
     (SELECT id_plano FROM plano WHERE nome = 'Anual')),

    ((SELECT id_interessado FROM interessado WHERE telefone = '11999990003'),
     (SELECT id_plano FROM plano WHERE nome = 'Pro'));
