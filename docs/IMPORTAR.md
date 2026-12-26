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

Item sem data ou valor válido é contado na tela e fica de fora. O arquivo de "Exportar tudo" não entra aqui; use "Importar cópia".

## Fatura, extrato e empréstimo (iPhone)

Só no iPhone, por enquanto. O arquivo pode dizer de que documento veio. Assim o app escolhe a conta e confere se a soma bate com o total. Um arquivo por documento.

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
- A data da parcela pode ser a da compra original: o app calcula o mês pela parcela.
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

- Entrada é positiva; saída, negativa. Sem `tipo`: é o app que reconhece pagamento de fatura e transferência entre contas suas.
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
