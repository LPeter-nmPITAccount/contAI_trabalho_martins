-- ============================================================================
-- Contaí — consultas (AV3 Banco de Dados)
-- 5 SELECTs com junção (JOIN) e agregação, cada um respondendo uma pergunta
-- real do negócio. Rodar depois do 01_criacao.sql e do 02_carga.sql.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1) Quantos contatos chegaram por assunto?
--    Pergunta de negócio: dos recados recebidos, qual assunto é o mais comum?
--    (ajuda a decidir, por exemplo, se vale a pena reforçar o FAQ de um tema)
-- ----------------------------------------------------------------------------
SELECT
    a.descricao     AS assunto,
    COUNT(*)        AS total_contatos
FROM contato c
JOIN assunto a ON a.id_assunto = c.id_assunto
GROUP BY a.descricao
ORDER BY total_contatos DESC;


-- ----------------------------------------------------------------------------
-- 2) Qual plano atrai mais interessados?
--    Pergunta de negócio: entre Pro e Anual, qual plano o visitante mais
--    marca interesse? (ajuda a priorizar qual plano destacar no site)
-- ----------------------------------------------------------------------------
SELECT
    p.nome              AS plano,
    COUNT(*)            AS total_interessados
FROM interessado_plano ip
JOIN plano p ON p.id_plano = ip.id_plano
GROUP BY p.nome
ORDER BY total_interessados DESC;


-- ----------------------------------------------------------------------------
-- 3) Quais pessoas enviaram mais de um contato?
--    Pergunta de negócio: quem já procurou o Contaí mais de uma vez?
--    (candidato a atendimento mais próximo, já que demonstrou interesse real)
-- ----------------------------------------------------------------------------
SELECT
    i.id_interessado,
    i.nome,
    i.email,
    i.telefone,
    COUNT(*)            AS total_contatos
FROM interessado i
JOIN contato c ON c.id_interessado = i.id_interessado
GROUP BY i.id_interessado  -- agrupar pela chave primária já basta: o Postgres
                           -- sabe que nome/email/telefone dependem só dela
HAVING COUNT(*) > 1
ORDER BY total_contatos DESC;


-- ----------------------------------------------------------------------------
-- 4) Quantos recursos tem cada plano e quanto custa por mês de cada um?
--    Pergunta de negócio: comparando Pro e Anual lado a lado, o Anual entrega
--    mais recursos pelo preço mensal equivalente, ou é só "o mesmo" mais caro?
-- ----------------------------------------------------------------------------
SELECT
    p.nome                                              AS plano,
    p.preco,
    p.periodicidade,
    COUNT(pr.id_recurso)                                AS total_recursos,
    CASE
        WHEN p.periodicidade = 'anual' THEN ROUND(p.preco / 12, 2)
        ELSE p.preco
    END                                                  AS preco_equivalente_mensal
FROM plano p
JOIN plano_recurso pr ON pr.id_plano = p.id_plano
GROUP BY p.id_plano, p.nome, p.preco, p.periodicidade
ORDER BY p.nome;


-- ----------------------------------------------------------------------------
-- 5) Quantos contatos vieram pelo formulário e quantos pelo chat da Taí,
--    por dia?
--    Pergunta de negócio: o chat da Taí está trazendo contato na mesma
--    proporção que o formulário, ou um canal domina o outro?
-- ----------------------------------------------------------------------------
SELECT
    c.data_envio::date  AS dia,
    c.origem,
    COUNT(*)            AS total_contatos
FROM contato c
GROUP BY c.data_envio::date, c.origem
ORDER BY dia, c.origem;
