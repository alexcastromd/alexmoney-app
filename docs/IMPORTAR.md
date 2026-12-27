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

- **App vazio e vários arquivos:** dá para importar direto da tela de boas-vindas ou de Contas, mesmo sem nenhuma conta cadastrada, e escolher vários arquivos de uma vez. Tudo passa por uma única tela de conferência antes de gravar, nesta ordem: potes, contas e cartões, extratos, faturas (da mais antiga para a mais nova), agendados e empréstimos.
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
{ "emprestimos": [ { "nome": "FIES", "parcela": 350.00, "faltam": 48, "juros": 0.5, "dia": 15 } ] }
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
    { "descricao": "Aluguel", "valor": 1800, "tipo": "gasto", "conta": "Nubank conta", "pote": "Aluguel", "repete": "mes", "proxima": "2027-01-05" },
    { "descricao": "Plantões", "valor": 5000, "tipo": "renda", "conta": "Nubank conta", "pj": true, "repete": "mes", "proxima": "2027-01-08" },
    { "descricao": "Boleto do curso", "valor": 320, "tipo": "gasto", "conta": "Nubank conta", "repete": "nao", "proxima": "2027-01-15" }
  ]
}
```

- `proxima`: a próxima vez. Se já passou e o item se repete, vale a seguinte, sem lançar as antigas. Dia 31 vira o último dia nos meses curtos.
- `repete`: `nao`, `semana`, `mes` ou `ano`. Sem ele, entra uma vez só. `parcelas` só vale para `nao`, em cartão.
- `tipo`: `gasto`, `renda` ou `transferencia`, com `para`. Um agendado com a mesma `descricao`, `tipo` e `repete` é atualizado.

### Contas, cartões, potes e metas

```json
{
  "contas": [ { "nome": "Nubank conta", "saldo": 1500.00, "data": "2026-12-26" } ],
  "cartoes": [ { "nome": "Nubank", "fechamento": 3, "vencimento": 10, "fatura_fechada": 0, "fatura_aberta": 820.40 } ],
  "potes": [
    { "nome": "Mercado", "grupo": "Dia a dia", "palavras": "mercado, feira", "meta": { "tipo": "completar", "valor": 900 }, "guardado": 350 },
    { "nome": "IPVA", "grupo": "Gastos anuais", "meta": { "tipo": "data", "valor": 2400, "ate": "2027-01", "repete": "ano" } },
    { "nome": "Reserva", "grupo": "Guardar", "meta": { "tipo": "mensal", "valor": 300, "total": 10000 } }
  ]
}
```

- No cartão, `minimo` (percentual do pagamento mínimo) e `juros` (rotativo ao mês, em %) são opcionais.
- Conta que já existe não muda. Cartão que já existe muda só fechamento, vencimento, mínimo e juros. Pote que já existe recebe grupo, palavras e meta.
- `saldo` vale no dia de `data`; lançamento de antes desse dia vem desmarcado.
- Meta `mensal` pede o valor todo mês (com `total`, até juntar esse total); `completar` pede o que falta para o pote voltar ao valor; `data` divide o valor até o mês de `ate`.
- `guardado`: dinheiro que já está separado, só em pote novo.
- Em app vazio, o arquivo com potes substitui os potes iniciais.

### Mais detalhe em um lançamento

| Campo | O que é |
|---|---|
| `observacao` | Texto livre, como garantia. |
| `dividir` | Compra em mais de um pote: `[{ "pote": "Mercado", "valor": 70 }, { "pote": "Casa", "valor": 30 }]`. As partes somam o `valor`. |
| `pj` | `true` em renda da PJ: separa o imposto pela porcentagem de Configurações. |
| `imposto` | Com `pj`, o valor do imposto em reais, se for outro. |

Todas as listas podem vir no mesmo arquivo ou em arquivos separados escolhidos de uma vez. Contas e potes entram primeiro, então os lançamentos podem citar os novos.
