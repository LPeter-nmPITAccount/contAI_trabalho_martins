# Esquema do banco — Contaí

Banco relacional (PostgreSQL, hospedado no Supabase) que sustenta a landing page do Contaí:
guarda os contatos recebidos pelo formulário e pelo chat da Taí, e os planos exibidos no site.
Este documento descreve o esquema que está implementado em `01_criacao.sql`.

## 1. Esquema relacional

Notação: `PK` = chave primária, `FK` = chave estrangeira, `→` indica para qual tabela a FK aponta.

```
assunto (id_assunto PK, descricao)

interessado (id_interessado PK, nome, email, telefone, data_cadastro)

plano (id_plano PK, nome, preco, periodicidade, destaque)

recurso (id_recurso PK, descricao)

contato (id_contato PK, mensagem, origem, consentimento, data_envio,
         id_interessado FK → interessado,
         id_assunto     FK → assunto)

interessado_plano (id_interessado PK,FK → interessado,
                    id_plano      PK,FK → plano,
                    data_interesse)

plano_recurso (id_plano   PK,FK → plano,
               id_recurso PK,FK → recurso)
```

Relacionamentos:

| Relacionamento | Cardinalidade | Como foi resolvido |
| --- | --- | --- |
| assunto classifica contato | 1:N | FK direta em `contato.id_assunto` |
| interessado envia contato | 1:N | FK direta em `contato.id_interessado` |
| interessado tem interesse em plano | N:N | tabela associativa `interessado_plano` |
| plano inclui recurso | N:N | tabela associativa `plano_recurso` |

## 2. Dicionário de dados

### assunto — opções do select do formulário

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_assunto | serial | PK | Identificador do assunto. |
| descricao | varchar(60) | NOT NULL, UNIQUE | Texto do assunto exibido no select do formulário. |

### interessado — a pessoa que deixou contato

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_interessado | serial | PK | Identificador da pessoa. |
| nome | varchar(120) | NOT NULL | Nome informado. |
| email | varchar(160) | UNIQUE, nulo permitido | E-mail normalizado (minúsculas, sem espaços); agrupa os envios da mesma pessoa. |
| telefone | varchar(20) | nulo permitido | Telefone/WhatsApp (vem do chat da Taí). |
| data_cadastro | timestamptz | NOT NULL, DEFAULT now() | Quando a pessoa apareceu pela primeira vez. |

Restrição de tabela: `CHECK (email IS NOT NULL OR telefone IS NOT NULL)` — toda pessoa precisa
ter pelo menos um meio de contato. O formulário sempre envia e-mail; o chat pode enviar só o
telefone, por isso nenhuma das duas colunas sozinha pode ser `NOT NULL`.

### plano — cards de planos do site

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_plano | serial | PK | Identificador do plano. |
| nome | varchar(40) | NOT NULL, UNIQUE | Nome exibido (Pro, Anual). |
| preco | numeric(8,2) | NOT NULL, CHECK (preco >= 0) | Preço cobrado no período. |
| periodicidade | varchar(10) | NOT NULL, CHECK IN ('mensal','anual') | Período de cobrança. |
| destaque | boolean | NOT NULL, DEFAULT false | Se o card leva a etiqueta "Mais popular". |

Não existe coluna de "preço por mês" guardada: para o plano Anual, esse valor é calculado na
hora da consulta (`preco / 12`), nunca armazenado — ver `03_consultas.sql`, consulta 4.

### recurso — itens listados nos planos

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_recurso | serial | PK | Identificador do recurso. |
| descricao | varchar(120) | NOT NULL, UNIQUE | Texto do item na lista do card. |

### contato — cada recado enviado

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_contato | serial | PK | Identificador do recado. |
| mensagem | varchar(1000) | nulo permitido | Texto do formulário (o chat pode não ter). |
| origem | varchar(10) | NOT NULL, CHECK IN ('formulario','chat') | Por qual porta o recado entrou. |
| consentimento | boolean | NOT NULL | Concordância com o uso dos dados (LGPD). |
| data_envio | timestamptz | NOT NULL, DEFAULT now() | Quando foi enviado. |
| id_interessado | integer | FK → interessado, NOT NULL, ON DELETE CASCADE | Quem enviou. |
| id_assunto | integer | FK → assunto, NOT NULL, ON DELETE RESTRICT | Assunto escolhido (o chat usa "Entrar na lista de espera"). |

### interessado_plano — associativa N:N

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_interessado | integer | PK composta, FK → interessado, ON DELETE CASCADE | Quem se interessou. |
| id_plano | integer | PK composta, FK → plano, ON DELETE CASCADE | Por qual plano. |
| data_interesse | timestamptz | NOT NULL, DEFAULT now() | Quando manifestou o interesse. |

### plano_recurso — associativa N:N

| Coluna | Tipo | Restrições | Descrição |
| --- | --- | --- | --- |
| id_plano | integer | PK composta, FK → plano, ON DELETE CASCADE | O plano. |
| id_recurso | integer | PK composta, FK → recurso, ON DELETE CASCADE | Recurso incluído nele. |

## 3. Decisões de chaves primárias

- **Chaves substitutas (`serial`) em `assunto`, `interessado`, `plano`, `recurso` e `contato`.**
  Nenhuma dessas tabelas tem uma coluna que sirva de identificador natural e estável: o nome de
  uma pessoa pode se repetir entre pessoas diferentes, e o e-mail/telefone podem ficar nulos
  (interessado só precisa ter um dos dois). Por isso cada uma recebe um `id` numérico próprio,
  gerado pelo banco, que nunca muda mesmo que os outros dados mudem.
- **Chave composta em `interessado_plano` e `plano_recurso`.** Nessas duas tabelas associativas,
  o par de ids (quem + o quê) já identifica a linha de forma única — não existe razão de negócio
  para "o mesmo interessado se interessar duas vezes pelo mesmo plano". Usar o par
  `(id_interessado, id_plano)` como PK, em vez de criar mais um `id` artificial, faz o próprio
  banco impedir essa duplicata automaticamente.

## 4. Decisões de chaves estrangeiras (ON DELETE)

| FK | Regra | Motivo |
| --- | --- | --- |
| contato.id_interessado | CASCADE | Se a pessoa pedir para apagar seus dados (LGPD), os recados dela somem junto — um contato sem dono não tem utilidade nem deveria sobreviver à exclusão da pessoa. |
| contato.id_assunto | RESTRICT | Impede apagar um assunto que já tem contatos associados, para não perder o histórico desses recados por engano. Para remover um assunto, seria preciso primeiro tratar os contatos que o usam. |
| interessado_plano.* (ambas as FKs) | CASCADE | O vínculo "fulano se interessou pelo plano X" só existe enquanto fulano e o plano X existem; apagando qualquer um dos dois, o vínculo perde sentido sozinho. |
| plano_recurso.* (ambas as FKs) | CASCADE | Mesmo raciocínio: o vínculo "plano X inclui o recurso Y" não sobrevive à exclusão do plano ou do recurso. |

## 5. Verificação de normalização

**1FN (valores atômicos, sem grupos repetidos):** nenhuma coluna guarda mais de um valor junto
(por exemplo, não existe uma coluna "recursos" com uma lista separada por vírgula em `plano`;
cada recurso é uma linha própria em `recurso`, ligada por `plano_recurso`). Todas as tabelas
cumprem a 1FN.

**2FN (nenhum atributo depende só de parte da chave, nas tabelas com chave composta):**
- `interessado_plano` tem só um atributo não-chave, `data_interesse`, que representa "quando
  *esse* interessado se interessou por *esse* plano" — depende do par completo
  `(id_interessado, id_plano)`, não de só um dos dois. Cumpre 2FN.
- `plano_recurso` não tem nenhum atributo não-chave; uma tabela só com a chave composta cumpre
  2FN trivialmente.

**3FN (nenhum atributo não-chave depende de outro atributo não-chave):** em todas as tabelas
com chave simples (`assunto`, `interessado`, `plano`, `recurso`, `contato`), cada coluna
descreve diretamente a entidade pelo seu id — por exemplo, em `plano`, `preco` e
`periodicidade` dependem de `id_plano`, não do `nome` do plano (dois planos diferentes poderiam,
em tese, ter o mesmo preço, sem que isso crie dependência entre as colunas). Não existe nenhuma
coluna calculada a partir de outra guardada na mesma tabela (o preço mensal do plano Anual, por
exemplo, não é uma coluna — é calculado na consulta, nunca armazenado). Cumpre 3FN.
