# Regras de cálculo

Referência do motor (`app/engine.js`). Toda regra daqui tem teste em `tests/engine.test.js`.
Os valores são inteiros, em centavos.

## 1. A conta que sempre fecha

Em qualquer mês:

> dinheiro nas contas = livre para distribuir + saldo de todos os potes + estouro no cartão ainda sem cobertura

Um teste confere essa igualdade em 400 históricos aleatórios, mês a mês.

## 2. O mês de um pote

> disponível = veio do mês anterior + distribuído + entrada direta − gasto

- Saldo positivo passa para o mês seguinte.
- **Estouro com dinheiro** (débito, Pix): o pote recomeça do zero e o valor sai do dinheiro livre do mês seguinte.
- **Estouro no cartão**: o pote recomeça do zero e o valor fica como dívida na fatura. Não mexe no dinheiro livre.
- **Misto**: o dinheiro do pote cobre primeiro o que saiu da conta.

## 3. Livre para distribuir

> livre = livre anterior + rendas + saldos iniciais e ajustes − distribuído − estouros com dinheiro do mês anterior

Distribuir em meses futuros reduz o livre de hoje, salvo se a renda daquele mês já cobrir. Renda só entra depois de recebida.

Se um estouro de agora for deixar o mês seguinte no negativo, a tela do mês avisa quanto falta. O livre de hoje não muda.

Qualquer lançamento com data futura fica agendado e só mexe no saldo, no pote e na fatura quando a data chega.

## 4. Cartão

Cada cartão tem um pote de pagamento.

- Compra com dinheiro no pote: o valor sai da categoria e vai para a reserva da fatura.
- Pagar a fatura é transferência, não gasto. Sai da reserva.
- Estorno volta para a categoria e sai da reserva.
- Estorno de compra parcelada: o que já caiu volta agora; as parcelas que ainda viriam são anuladas mês a mês. O crédito entra inteiro em uma fatura.
- O cartão só aparece como coberto quando há dinheiro para toda a dívida que já entrou no orçamento, não só para a próxima fatura.
- Dívida que já existia não tem dinheiro separado; é preciso distribuir para o cartão.

## 5. Adaptações ao Brasil (não existem no YNAB)

- **Fatura:** compra antes do dia do fechamento entra na fatura que está fechando; no dia do fechamento ou depois, na seguinte. Dá para trocar a fatura em cada lançamento.
- **Parcelas:** 12x ocupa uma parcela por mês no orçamento e uma por fatura. Os centavos que sobram ficam na primeira.
- **Pagamento parcial:** pagamentos quitam a fatura mais antiga primeiro. O que venceu em aberto soma na próxima. Juros não são adivinhados: lance quando aparecerem.
- **Fatura parcelada pelo banco:** tira o valor da fatura atual e cria as parcelas novas, já com juros, nas próximas.
- **Renda PJ:** uma porcentagem vai direto para o pote de impostos. Mudar a porcentagem não altera recebimentos antigos.
- **Empréstimos:** saldo estimado pela tabela Price com as parcelas que faltam. As pagas são contadas pelo valor: o que saiu do pote no mês, dividido pela parcela e arredondado.

## 6. Metas

- **Guardar mais X todo mês:** falta = X − distribuído no mês.
- **Completar até X:** falta = X − (saldo que veio + distribuído). Em mês futuro, o saldo que viria não conta, porque ainda pode ser gasto.
- **Juntar X até uma data:** (X − já juntado no período) ÷ meses que restam, incluindo este. Conta o que foi distribuído, não o saldo, para que pagar uma parte antes não reabra a meta. O pote mostra quanto já saiu; com "Repor o que sair antes da data", a meta passa a olhar o saldo. Se repete todo ano, o período novo começa no mês seguinte ao vencimento e aproveita o saldo que sobrou.
- Se o pote estourou, falta pelo menos o valor do estouro.

**Distribuir** segue esta ordem, sem passar do dinheiro livre: estouros, faturas por vencimento, empréstimos, metas com data, metas mensais e, por último, o resto da dívida dos cartões.

### Outros recursos

- **Compra dividida:** cada parte vai para o seu pote e tem as suas parcelas. As partes precisam somar o total.
- **Agendados:** entram quando a data chega e o app é aberto. Podem se repetir ou entrar uma vez só. O identificador é fixo por data, então dois aparelhos não duplicam. Dia 31 vira o último dia nos meses curtos. Um gasto que ainda vai cair no mês conta no que falta para o pote.
- **Distribuir:** "O que falta" nunca passa do dinheiro livre. As opções por mês passado, gasto ou média podem passar, e a tela avisa.
- **Resumo do mês:** "Metas" soma o que cada meta pede no mês, já recebido ou não. "Falta" é o que "Distribuir" daria com dinheiro de sobra: metas, estouros e dívida dos cartões, sem contar duas vezes a compra no cartão que o pote ainda não cobriu.
- **Adiar meta:** a meta não pede dinheiro naquele mês; estouros e agendados continuam pedindo.
- **Conferência:** o saldo conferido soma só o que foi marcado como visto no banco. Se houver diferença, o app cria um ajuste.
- **Idade do dinheiro:** média das 10 últimas saídas das contas, usando primeiro o dinheiro que entrou primeiro.

## 7. Diferenças em relação ao YNAB

- Cartão com crédito a favor (você pagou a mais): o YNAB soma esse crédito ao dinheiro livre e trata o cartão como conta comum até o crédito acabar. Aqui o crédito abate as próximas faturas e não vira dinheiro livre; a reserva que sobrar aparece como "separados a mais", e você decide quando tirar.
- **Distribuir** põe as faturas antes das metas. O YNAB deixa os cartões por último, e aqui só o resto da dívida fica no fim.
- Ajuste em cartão muda a dívida, sem mexer no dinheiro livre.

## 8. Fontes

Central de ajuda do YNAB, lida em dezembro de 2026:

- [Underfunded Logic](https://support.ynab.com/en_us/underfunded-a-guide-BJwPhQO09)
- [Target Types](https://support.ynab.com/en_us/getting-started-with-targets-ryAEP08xC)
- [When the Month Rolls Over](https://support.ynab.com/en_us/when-the-month-rolls-over-a-guide-rkyyd6qC9)
- [Credit Cards with a Positive Balance](https://support.ynab.com/en_us/credit-cards-with-a-positive-balance-an-overview-By_H6uzJo)
- [Especificação da API](https://api.ynab.com/papi/open_api_spec.yaml), campos `goal_*`: valor do mês calculado sobre o que foi distribuído no período e os meses restantes, incluindo o atual

O YNAB não publica a fórmula exata do valor mensal da meta com data. A divisão em partes iguais daqui segue a descrição desses campos.

Lidas só em resumos de busca: [Credit Card Refunds and Returns](https://support.ynab.com/en_us/credit-card-refunds-and-returns-H1J7qDWkj) e [Handling Credit Cards](https://support.ynab.com/en_us/handling-credit-cards-overview-ry7cNub1s).
