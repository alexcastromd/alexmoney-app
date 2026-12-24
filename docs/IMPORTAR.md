# Importar JSON

Em Contas, "Importar extrato" aceita OFX, CSV e JSON (arquivo ou texto colado). Nada é gravado antes da sua conferência.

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
| `parcelas`, `parcela` | Total de parcelas e em qual começar. Se a descrição trouxer "3/10" e não houver `parcelas`, o valor é o de uma parcela. |
| `fatura` | Mês de vencimento, `2027-01`. Sem ele, vale o dia do fechamento. |
| `para` | Destino da transferência. Pagar fatura é transferência da conta para o cartão. |
| `id` | Identificador do banco, para não duplicar. Não invente: um `id` repetido é tratado como já lançado. |

Item sem data ou valor válido é contado na tela e fica de fora. O arquivo de "Baixar cópia" não entra aqui; use "Restaurar cópia".
