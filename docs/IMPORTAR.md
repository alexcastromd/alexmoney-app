# Importar JSON

Em Contas, "Importar" aceita OFX, CSV e JSON (arquivo ou texto colado). Nada é gravado antes da sua conferência.

```json
[
  { "data": "2026-12-20", "valor": 85.90, "descricao": "Padaria", "conta": "Nubank", "pote": "Mercado" },
  { "data": "2026-12-20", "valor": 600, "descricao": "Tênis", "conta": "Nubank", "parcelas": 6 },
  { "data": "2026-12-10", "valor": 1200, "tipo": "transferencia", "conta": "Nubank conta", "para": "Nubank" }
]
```

A lista também pode vir dentro de um objeto, como `{ "gastos": [...] }`.

| Campo | O que é |
|---|---|
| `data` | Obrigatório. `2026-12-20` ou `20/12/2026`. |
| `valor` | Obrigatório. Em reais: `85.9` ou `"85,90"`. Em compra parcelada, o total. |
| `descricao` | Também serve para adivinhar o pote. |
| `conta` | Nome da conta ou do cartão no app. Sem ele, vale a conta escolhida na tela. |
| `pote` | Nome do pote. Sem ele, o app adivinha pelo nome e pelo histórico. |
| `tipo` | `gasto`, `renda`, `estorno` ou `transferencia`. Sem ele, a chave "Gasto é valor positivo" decide. |
| `parcelas`, `parcela` | Total de parcelas e em qual começar; o valor é o da compra inteira. Com `"parcela": "3/10"` e sem `parcelas`, o valor é o de uma parcela, como vem na fatura. |
| `fatura` | Mês de vencimento, `2027-01`. Sem ele, vale o dia do fechamento. |
| `para` | Destino da transferência. Pagar fatura é transferência da conta para o cartão. |
| `id` | Identificador do banco, para não duplicar. Não invente: um `id` repetido é tratado como já lançado. |

Item sem data ou valor válido, ou com campo fora das regras, aparece na lista de recusados com o motivo e fica de fora. Um JSON cortado/inválido ou que mistura `fatura` e `extrato` na mesma lista é recusado inteiro com aviso. O arquivo de "Exportar tudo" não entra aqui; use "Importar cópia".

## Fatura, extrato e empréstimo (iPhone)

Só no iPhone, por enquanto. O arquivo pode dizer de que documento veio. Assim o app escolhe a conta e confere se a soma bate com o total.

- **Tela organizada por tipo:** na tela Importar você pode escolher o que quer trazer (Fatura de cartão, Extrato de conta, Gastos e lançamentos, Contas e cartões, Potes e caixinhas, Distribuição nos potes, Agendados e empréstimos ou Vários arquivos juntos). Depois de ler o arquivo, a tela se adapta ao conteúdo e mostra controles e resumos específicos para cada tipo — e, quando há vários tipos no mesmo lote, oferece pílulas de filtro no topo.
- **App vazio e vários arquivos:** dá para importar direto da tela de boas-vindas ou de Contas, mesmo sem nenhuma conta cadastrada, e escolher vários arquivos de uma vez. Tudo passa por uma única tela de conferência antes de gravar, nesta ordem: potes, contas e cartões, extratos, faturas (da mais antiga para a mais nova), agendados, empréstimos e, por último, distribuição nos potes.
- **Arquivos sem cabeçalho (CSV e OFX):** quando há mais de uma conta ou cartão no app, a tela pede para você escolher qual conta recebe o arquivo em vez de adivinhar. Em OFX, se o banco repetir o mesmo `FITID` em lançamentos diferentes, o app avisa sem descartar a compra real.
- **Conta ou cartão que ainda não existe:** se um extrato, fatura ou transferência citar uma conta ou cartão que não está no app nem nos outros arquivos, a própria tela de importação oferece criar (ou escolher um existente) antes de gravar — sempre só depois da sua confirmação. Para conta, sugere `saldo_inicial` na data do primeiro lançamento; para cartão, sugere o dia de vencimento a partir de `vencimento` e pede o dia de fechamento, sem inventar. Em pagamento de fatura cujo cartão não existe no app, também dá para lançar como gasto.
- **Mesmo nome entre conta e cartão:** não bloqueia a importação; a tela permite renomear ou escolher uma conta/cartão existente.
- **Sem duplicar:** importar o mesmo arquivo de novo não duplica lançamentos, contas, cartões, potes, agendados nem empréstimos; compras de mesmo valor casam primeiro pela data exata.

### Fatura de cartão

```json
{
  "fatura": { "cartao": "Nubank", "vencimento": "2027-01-10", "total": 278.50, "saldo_anterior": 0 },
  "lancamentos": [
    { "data": "2026-12-20", "valor": 85.90, "descricao": "Padaria Central" },
    { "data": "2026-10-15", "valor": 200.00, "descricao": "Loja de tênis", "parcela": "3/6" },
    { "data": "2026-12-22", "valor": -10.00, "descricao": "Estorno loja" },
    { "data": "2027-01-03", "valor": 2.60, "descricao": "IOF" }
  ]
}
```

- Compra e encargo são positivos; estorno e crédito, negativos.
- `total` menos `saldo_anterior` (o que ficou sem pagar da fatura passada) tem que dar a soma dos itens.
- `saldo_anterior` positivo é lançado como dívida na fatura anterior quando ela ainda não está no app (e não duplica se o saldo já vier como um lançamento do arquivo).
- A data da parcela pode ser a da compra original: o app calcula o mês pela parcela. Expressões de medida ou duração na descrição (como `3/4 polegada` ou `2 de 3 noites`) sem a palavra `parcela` não viram compras parceladas.
- Estorno no valor total de uma compra parcelada do mesmo cartão anula as parcelas mês a mês no orçamento mantendo o crédito inteiro na fatura.
- O campo `fatura` em um item (ex.: `"fatura": "2026-12"`) direciona aquele lançamento ou crédito para a fatura indicada.
- "Parcelamento de fatura" novo entra marcado quando o mesmo arquivo traz o crédito correspondente; parcelas já previstas por uma fatura anterior aparecem como "já lançado".
- O pagamento da fatura passada não entra.

### Extrato de conta

```json
{
  "extrato": { "conta": "Nubank conta", "saldo_inicial": 1000.00, "saldo_final": 1450.00 },
  "lancamentos": [
    { "data": "2026-12-05", "valor": 700.00, "descricao": "Pix recebido Maria" },
    { "data": "2026-12-10", "valor": -250.00, "descricao": "Pagamento de fatura Nubank" }
  ]
}
```

- Entrada é positiva; saída, negativa.
- Com `"tipo": "transferencia"` e `"para"`, o pagamento abate a fatura do cartão indicado. Com `"tipo": "gasto"`, entra como gasto comum (útil quando a fatura paga não está no app).
- Sem `tipo`: o app reconhece pagamento de fatura por qualquer palavra que diferencie o cartão (sem confundir contas de consumo como telefonia ou energia, e perguntando quando mais de um cartão do mesmo banco empata), e junta transferências/Pix de mesmo valor entre contas suas em uma transferência só quando os nomes das partes não conflitam.
- `saldo_inicial` mais os itens tem que dar `saldo_final`.

### Empréstimos

```json
{ "emprestimos": [ { "nome": "Faculdade", "parcela": 350.00, "faltam": 48, "juros": 0.5, "dia": 15 } ] }
```

| Campo | O que é |
|---|---|
| `nome` | Obrigatório. Se já houver um empréstimo com esse nome, ele é atualizado. |
| `parcela` | Obrigatório. Valor de uma parcela, em reais. |
| `faltam` | Obrigatório. Quantas parcelas ainda não foram pagas, de 1 a 1200. |
| `juros` | Ao mês, em %, de 0 a 30. |
| `dia` | Dia do vencimento, de 1 a 31. |

`emprestimos` pode vir no mesmo arquivo de uma fatura ou de um extrato.

### Contas fixas e agendados

```json
{
  "agendados": [
    { "descricao": "Aluguel", "valor": 1800, "tipo": "gasto", "conta": "Nubank conta", "pote": "Aluguel", "repete": "mes", "proxima": "2027-01-05", "perguntar": true },
    { "descricao": "Trabalho extra", "valor": 5000, "tipo": "renda", "conta": "Nubank conta", "pj": true, "repete": "mes", "proxima": "2027-01-08" },
    { "descricao": "Boleto do curso", "valor": 320, "tipo": "gasto", "conta": "Nubank conta", "repete": "nao", "proxima": "2027-01-15" }
  ]
}
```

- `proxima`: a próxima vez. Se já passou e o item se repete, vale a seguinte, sem lançar as antigas. Dia 31 vira o último dia nos meses curtos.
- `repete`: `nao`, `semana`, `mes` ou `ano`. Sem ele, entra uma vez só. `parcelas` só vale para `nao`, em cartão.
- `perguntar`: opcional (`true` ou `false`). Com `true`, na data o app pergunta **"Já pagou?"** / **"Já recebeu?"** antes de mexer no saldo; sem ele, um agendado novo lança sozinho e um já existente mantém a configuração atual.
- `tipo`: `gasto`, `renda` ou `transferencia`, com `para`. Um agendado com a mesma `descricao`, `tipo` e `repete` é atualizado.

### Contas, cartões, grupos, potes e metas

```json
{
  "grupos": ["Casa", "Dia a dia", "Gastos anuais", "Guardar"],
  "contas": [ { "nome": "Nubank conta", "saldo": 1500.00, "data": "2026-12-26" } ],
  "cartoes": [ { "nome": "Nubank", "fechamento": 3, "vencimento": 10, "fatura_fechada": 0, "fatura_aberta": 820.40 } ],
  "potes": [
    { "nome": "Água", "grupo": "Casa", "icone": "drop", "ordem": 1 },
    { "nome": "Mercado", "grupo": "Dia a dia", "icone": "cart", "ordem": 1, "palavras": "mercado, feira", "meta": { "tipo": "completar", "valor": 900 }, "guardado": 350 },
    { "nome": "IPVA", "grupo": "Gastos anuais", "meta": { "tipo": "data", "valor": 2400, "ate": "2027-01", "repete": "ano" } },
    { "nome": "Reserva", "grupo": "Guardar", "meta": { "tipo": "mensal", "valor": 300, "total": 10000 } }
  ]
}
```

- `grupos`, `icone` e `ordem` são opcionais:
  - `grupos`: define a ordem dos grupos no Plano (nunca é lido como lista de lançamentos). Os grupos que não vierem ficam no fim, e grupos vazios somem do Plano.
  - `ordem`: posição do pote dentro do seu grupo (inteiro `>= 0`).
  - `icone`: chave do ícone (mesmas 30 chaves no iPhone e na web). Ícone desconhecido gera aviso na conferência e mantém o ícone atual (ou o sugerido pelo nome em pote novo). Pote sem ícone recebe um sugerido pelo nome; a etiqueta cinza (`tag`) só aparece quando nada combinar.
  - **Chaves válidas de `icone`:** `house`, `bolt`, `drop`, `flame`, `phone`, `box`, `cart`, `fork`, `cup`, `car`, `heart`, `pill`, `ticket`, `shirt`, `bag`, `scissors`, `play`, `gift`, `people`, `badge`, `book`, `doc`, `plane`, `percent`, `split`, `shield`, `school`, `paw`, `bank`, `tag`.
- No cartão, `minimo` (percentual do pagamento mínimo) e `juros` (rotativo ao mês, em %) são opcionais.
- Conta que já existe não muda. Cartão que já existe muda só fechamento, vencimento, mínimo e juros.
- **Pote que já existe:** é atualizado pelo nome, sem duplicar e **sem mudar gastos, distribuição, saldo, meta ou palavras** — atualiza apenas grupo, ícone válido e ordem (e volta a aparecer se estava oculto).
- **Empréstimo e pote com o mesmo nome:** o pote de um empréstimo também pode mudar de grupo, ícone e ordem sem perder a ligação. Se o arquivo trouxer o pote e o empréstimo com o mesmo nome em um app vazio, o app cria um pote só.
- `saldo` vale no dia de `data`; lançamento de antes desse dia vem desmarcado.
- Meta `mensal` pede o valor todo mês (com `total`, até juntar esse total); `completar` pede o que falta para o pote voltar ao valor; `data` divide o valor até o mês de `ate`.
- `guardado`: dinheiro que já está separado, só em pote novo.
- Em app vazio, o arquivo com potes substitui os potes iniciais.

### Distribuição nos potes

Pode vir sozinho ou junto com qualquer outro bloco no mesmo arquivo.

```json
{
  "distribuicao": [
    { "mes": "2026-12", "pote": "Mercado", "valor": 700.00 },
    { "mes": "2026-12", "pote": "Luz", "valor": 150.00 },
    { "mes": "2026-12", "cartao": "Cartão Teste", "valor": 400.00 }
  ]
}
```

| Campo | O que é |
|---|---|
| `mes` | Obrigatório. Mês no formato `AAAA-MM` (ex.: `"2026-12"`). |
| `pote` | Nome do pote no app. Use `pote` **ou** `cartao`, nunca os dois na mesma linha. |
| `cartao` | Nome do cartão no app, para definir a reserva de pagamento da fatura daquele cartão. |
| `valor` | Obrigatório. Total distribuído naquele pote ou cartão no mês, em reais (`>= 0`). Valor `0` zera. |

Regras da distribuição:
- **Substitui, não soma:** o valor substitui o que estava distribuído naquele pote/cartão e mês. Importar o mesmo arquivo duas vezes não muda nada; potes, cartões e meses fora do arquivo ficam como estão.
- **Aplicada por último:** entra depois de contas, cartões, potes, lançamentos, agendados e empréstimos do mesmo lote.
- **Comparação de nomes:** ignora maiúsculas, acentos e espaços extras. Se o nome não existir no app ou servir para mais de um pote/cartão, o app não cria nem adivinha — permite escolher na tela ou pular.
- **Linhas recusadas e repetidas:** linhas com mês inválido (ex.: `"2026-13"`), valor negativo/inválido, ou com `pote` e `cartao` juntos (ou nenhum dos dois) são recusadas com o motivo. Linhas repetidas para o mesmo pote/cartão e mês avisam e pedem para escolher qual valor usar, sem somar.
- **Sem mexer em saldos nem faturas:** distribuir não cria lançamentos e não muda saldo de conta, valor de fatura nem saldo depois das faturas.
- **Conferência e dinheiro livre:** antes de gravar, a tela mostra por mês cada pote/cartão, o valor de agora, o valor novo e o "Livre para distribuir" antes e depois, permitindo desmarcar cada linha. Se o total passar do dinheiro livre, o app avisa quanto falta e pede confirmação, sem cortar valores sozinho.
- **Desfazer:** a importação inteira (incluindo potes, grupos e distribuição) pode ser desfeita de uma vez pelo botão Desfazer.

### Mais detalhe em um lançamento

| Campo | O que é |
|---|---|
| `observacao` | Texto livre, como garantia. |
| `dividir` | Compra em mais de um pote: `[{ "pote": "Mercado", "valor": 70 }, { "pote": "Casa", "valor": 30 }]`. As partes somam o `valor`. |
| `pj` | `true` em renda da PJ: separa o imposto pela porcentagem de Configurações. |
| `imposto` | Com `pj`, o valor do imposto em reais, se for outro. |

Todas as listas podem vir no mesmo arquivo ou em arquivos separados escolhidos de uma vez. Contas e potes entram primeiro, então os lançamentos podem citar os novos; a ordem de grupos/potes entra depois de empréstimos e a distribuição entra por último.

## Instruções de conversão para IA

Se você enviar PDFs de fatura, extratos, planilhas ou anotações para uma IA gerar o JSON do Alexmoney (iPhone), pode colar as instruções abaixo junto com os documentos:

```text
Converta os documentos financeiros enviados em um ou mais arquivos JSON válidos para o app Alexmoney (iPhone), seguindo estritamente estas regras:

1. Formato geral:
   - Valores sempre em reais com ponto decimal (ex.: 85.90), nunca texto com "R$".
   - Datas em "AAAA-MM-DD" e meses em "AAAA-MM".
   - Um arquivo por fatura ou por extrato (nunca misturar "fatura" e "extrato" no mesmo JSON).
   - Blocos aceitos (sozinhos ou juntos): "grupos", "potes", "contas", "cartoes", "emprestimos", "agendados", "fatura" + "lancamentos", "extrato" + "lancamentos", e "distribuicao".

2. Fatura de cartão:
   - Cabeçalho: "fatura": { "cartao": "...", "vencimento": "AAAA-MM-DD", "total": 0.00, "saldo_anterior": 0.00 }.
   - Em "lancamentos": compra/encargo positivo, estorno/crédito negativo. Não incluir o pagamento da fatura passada.
   - Em compra parcelada vinda da fatura, usar "parcela": "3/6" (sem "parcelas") e "valor" de UMA parcela; a data pode ser a da compra original.
   - Confira antes de entregar: soma dos itens == total - saldo_anterior.

3. Extrato de conta:
   - Cabeçalho: "extrato": { "conta": "...", "saldo_inicial": 0.00, "saldo_final": 0.00 }.
   - Em "lancamentos": entrada positiva, saída negativa. Use "tipo": "transferencia" com "para" quando for pagamento de fatura ou transferência entre contas do usuário.
   - Confira antes de entregar: saldo_inicial + soma dos itens == saldo_final.

4. Grupos, contas, cartões, potes, agendados e empréstimos:
   - "grupos": ["Casa", "Dia a dia", ...] (opcional; define a ordem dos grupos no Plano; omitidos ficam no fim e grupos vazios somem).
   - "contas": [{ "nome": "...", "saldo": 0.00, "data": "AAAA-MM-DD" }]
   - "cartoes": [{ "nome": "...", "fechamento": 1..31, "vencimento": 1..31, "fatura_fechada": 0, "fatura_aberta": 0, "minimo": 15, "juros": 15 }] (não inventar fechamento/vencimento se não constar).
   - "potes": [{ "nome": "...", "grupo": "...", "icone": "drop", "ordem": 1, "palavras": "...", "meta": { "tipo": "mensal|completar|data", "valor": 0, "ate": "AAAA-MM", "repete": "ano", "total": 0 }, "guardado": 0 }]
     - "grupo", "icone" e "ordem" (posição dentro do grupo, inteiro >= 0) são opcionais.
     - Chaves válidas para "icone": house, bolt, drop, flame, phone, box, cart, fork, cup, car, heart, pill, ticket, shirt, bag, scissors, play, gift, people, badge, book, doc, plane, percent, split, shield, school, paw, bank, tag.
     - Se não souber o ícone, omita "icone" (o app sugere pelo nome). Não invente chaves fora da lista.
     - Pote existente é atualizado pelo nome sem duplicar e sem alterar gastos, distribuição, saldo, meta ou palavras (só grupo, ícone e ordem). Use o mesmo nome do empréstimo se quiser organizar o pote dele.
   - "emprestimos": [{ "nome": "...", "parcela": 0.00, "faltam": 1..1200, "juros": 0.0, "dia": 1..31 }]
   - "agendados": [{ "descricao": "...", "valor": 0.00, "tipo": "gasto|renda|transferencia", "conta": "...", "para": "...", "pote": "...", "repete": "nao|semana|mes|ano", "proxima": "AAAA-MM-DD", "pj": false, "perguntar": false }]
     - "perguntar" é opcional (true pergunta "Já pagou?"/"Já recebeu?" na data antes de mexer no saldo; false ou omitido lança sozinho / preserva o atual).

5. Distribuição nos potes ("distribuicao"):
   - Formato: "distribuicao": [ { "mes": "AAAA-MM", "pote": "Nome do pote", "valor": 0.00 }, { "mes": "AAAA-MM", "cartao": "Nome do cartão", "valor": 0.00 } ].
   - Cada linha deve ter "pote" OU "cartao" (nunca os dois juntos, nem nenhum).
   - "valor" é o TOTAL distribuído naquele pote ou reserva de cartão naquele mês (>= 0; valor 0 zera). Ele substitui o valor do mês, não soma.
   - Não repetir o mesmo pote/cartão no mesmo mês.
   - Usar nomes exatos de potes e cartões já existentes ou definidos em "potes"/"cartoes" do mesmo arquivo.
   - Não inventar valores nem cortar automaticamente; confira se a soma cabe no dinheiro livre do mês.
```

