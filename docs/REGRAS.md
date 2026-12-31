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

O que você lança com data futura fica agendado e só mexe no saldo, no pote e na fatura quando a data chega.

## 4. Cartão

Cada cartão tem um pote de pagamento.

- Compra com dinheiro no pote: o valor sai da categoria e vai para a reserva da fatura.
- Pagar a fatura é transferência, não gasto. Sai da reserva.
- Estorno volta para a categoria e sai da reserva.
- Estorno de compra parcelada: o que já caiu volta agora; as parcelas que ainda viriam são anuladas mês a mês. O crédito entra inteiro em uma fatura.
- Dívida que já existia não tem dinheiro separado; é preciso distribuir para o cartão.

## 5. Adaptações ao Brasil

- **Fatura:** compra antes do dia do fechamento entra na fatura que está fechando; no dia do fechamento ou depois, na seguinte. Dá para trocar a fatura em cada lançamento. Mudar o fechamento ou o vencimento vale da fatura aberta em diante; as compras de faturas fechadas ficam onde estavam.
- **Parcelas:** 12x ocupa uma parcela por mês no orçamento e uma por fatura. Os centavos que sobram ficam na primeira.
- **Pagamento parcial:** pagamentos quitam a fatura mais antiga primeiro. O que venceu em aberto soma na próxima. Juros não são adivinhados: lance quando aparecerem.
  - No iPhone, pagar a fatura sugere também o pagamento mínimo (100% do saldo anterior em aberto + 100% de parcelas de parcelamento de fatura + o percentual do contrato sobre o restante; 15% se o cartão não informar), diferencia rotativo (mínimo pago até o vencimento) de atraso (abaixo do mínimo ou sem pagamento) e mostra estimativa visual de juros (a taxa do cartão; 15% a.m. se não informada) e IOF (0,38% + 0,0082%/dia em 30 dias), sem lançar encargos automaticamente.
- **Dia útil (iPhone):** fatura, conta agendada ou parcela de empréstimo que vence em sábado, domingo, feriado nacional, Carnaval, Sexta-feira Santa, Corpus Christi ou 31/12 vale no dia útil seguinte (Lei 7.089/1983). Feriado estadual ou municipal não entra.
- **Avisos (iPhone):** com "Avisar vencimentos" ligado, o iPhone avisa na véspera e no dia, às 9h: faturas em aberto, gastos agendados que saem de conta e parcelas de empréstimo ainda não pagas no mês. Cobrem os próximos 60 dias e são refeitos a cada mudança.
- **Sincronização (iPhone e Mac):** um arquivo num repositório privado do GitHub, cifrado com a senha (PBKDF2 + AES-GCM). Junta o que mudou dos dois lados desde a última sincronização; no mesmo item vale a mudança mais recente. Nada é gravado sem a pessoa confirmar. Depois de restaurar cópia ou apagar tudo, o estado em comum é esquecido, para a sincronização nunca apagar por causa disso.
- **Atalhos (iPhone):** "Lançar por texto de notificação" lê o aviso do banco; "Lançar compra da Carteira" recebe valor, estabelecimento e o cartão escolhido na lista; "Lançar gasto rápido" pergunta valor, lugar, conta e pote (e não descarta repetição). Há ainda ver o saldo para distribuir, ver o saldo de um pote e abrir o registro. Só lança compra, Pix ou recebimento; recusa, estorno, fatura e lembrete ficam de fora. Mesmo valor em menos de 2 minutos não entra duas vezes. Com o iPhone bloqueado, o aviso entra quando o app for aberto.
- **Fatura parcelada pelo banco:** tira o valor da fatura atual e cria as parcelas novas, já com juros, nas próximas.
  - No iPhone, o dinheiro que já estava separado para esse valor passa do cartão para o pote "Parcelamento de fatura" e vai pagando as parcelas. Os juros faltam no fim. "Repetir o mês passado" não repete essa passagem.
- **Dívida sem dinheiro separado:** dívida deste mês e dos anteriores menos a reserva do cartão. Aparece mesmo com a próxima fatura coberta.
- **Cheque especial (iPhone):** saldo negativo em conta bancária reduz "Em contas" no Saldo depois das faturas, destaca "No cheque especial" na lista e na tela da conta, estima encargos em 30 dias pelo teto do Banco Central (8% a.m. + IOF PF, só visual) e oferece atalho para lançar juros.
- **Renda PJ:** uma porcentagem vai direto para o pote de impostos e conta como distribuída na meta dele. Mudar a porcentagem não altera recebimentos antigos.
- **Empréstimos:** saldo estimado pela tabela Price com as parcelas que faltam. As pagas são contadas pelo total do mês dividido pela parcela: atrasadas pagas juntas contam todas, multa pequena não conta, estorno desconta. O que passa das parcelas já vencidas é amortização: sai inteiro do saldo, sem juros, e encurta o prazo.
- **Conta no campo:** vezes e dividir vêm antes de mais e menos; `/2` usa o valor atual.

## 6. Metas

- **Guardar mais X todo mês:** falta = X − distribuído no mês.
- **Guardar X todo mês até juntar T** (reserva): falta = o menor entre X e T − saldo que veio, menos o distribuído. Ao chegar em T, para de pedir; se o dinheiro for usado, volta a pedir. A sugestão de T é 3 ou 6 vezes o gasto de um mês comum.
- **Completar até X:** falta = X − (saldo que veio + distribuído). Em mês futuro, o saldo que viria não conta, porque ainda pode ser gasto.
- **Juntar X até uma data:** (X − já juntado no período) ÷ meses que restam, incluindo este. Conta o que foi distribuído, não o saldo, para que pagar uma parte antes não reabra a meta. O pote mostra quanto já saiu; com "Repor o que sair antes da data", a meta passa a olhar o saldo. Se repete todo ano, o período novo começa no mês seguinte ao vencimento e aproveita o saldo que sobrou. Trocar uma data que já passou recomeça a contagem.
- Se o pote estourou, falta pelo menos o valor do estouro.

**Distribuir** segue esta ordem, sem passar do dinheiro livre. No iPhone:

1. O que já saiu da conta além do que o pote tinha.
2. Potes essenciais, marcados pela pessoa: a meta, os agendados do mês e o que estiver no vermelho.
3. O mínimo de cada dívida: a parcela do empréstimo e o pagamento mínimo da fatura (que inclui o saldo vencido inteiro), por data.
4. As outras contas, por vencimento: agendados e metas com data neste mês.
5. O que estourou no cartão e o resto das faturas, pelo vencimento.
6. As outras metas: primeiro as com data mais à frente.

O que não couber aparece em "Fica de fora", com quanto falta para o mínimo da fatura. Nenhum pote começa marcado como essencial.

A web ainda usa a ordem antiga: potes no vermelho; o que tem data (agendados, empréstimos, faturas inteiras e metas com data), com fatura vencida na frente; e as outras metas.

**Cobrir** e **Corrigir** tiram dinheiro nesta ordem, sempre do maior saldo para o menor: potes sem meta, potes com meta e, por último, os que já têm compromisso (imposto, empréstimo, meta com data, reserva com total). Corrigir aparece quando o livre fica negativo e preserva os agendados do mês.

### Outros recursos

- **Virada do mês:** até o dia 10, o app mostra como o mês anterior terminou: sobra que continua nos potes, estouro que saiu do livre e estouro que ficou no cartão.
- **Metas e renda:** soma o que as metas pedem no mês (no iPhone, também as parcelas do cartão que nenhuma meta conta) e compara com a renda comum, que é o maior valor entre a média dos últimos 3 meses com renda e as rendas agendadas (semanal × 52 ÷ 12, anual ÷ 12). Meta adiada ou com data vencida não conta.
- **Gasto de um mês comum:** média dos últimos 3 meses com gasto; sem histórico, a soma das metas mensais.
- **Compra dividida:** cada parte vai para o seu pote e tem as suas parcelas. As partes precisam somar o total.
- **Agendados:** entram quando a data chega e o app é aberto. Podem se repetir ou entrar uma vez só. O identificador é fixo por data, então dois aparelhos não duplicam. Dia 31 vira o último dia nos meses curtos. Um gasto que ainda vai cair no mês conta no que falta para o pote.
  - No iPhone, cada agendado pode ficar como **"Lançar sozinho"** (padrão, inclusive para os que já existiam) ou **"Perguntar antes"** (`ask`). No segundo caso, na data ele não mexe no saldo nem na fatura e pergunta **"Já pagou?"** ou **"Já recebeu?"** com **Sim**, **Ainda não** (oculta do Início só naquele dia, `postponed`) e **Mudar data** (em repetição, muda só aquela vez). O saldo só muda depois do **Sim**.
- **Distribuir:** "O que falta" nunca passa do dinheiro livre. As opções por mês passado, gasto ou média podem passar, e a tela avisa.
- **Sem pote:** o aviso conta os lançamentos de todos os meses, também estornos e partes de compras divididas.
- **Adiar meta:** a meta não pede dinheiro naquele mês; estouros e agendados continuam pedindo.
- **Conferência:** o saldo conferido soma só o que foi marcado como visto no banco. Se houver diferença, o app cria um ajuste.
- **Idade do dinheiro:** média das 10 últimas saídas das contas, usando primeiro o dinheiro que entrou primeiro.

- **Importar, transferências:** Pix, TED ou transferência de mesmo valor em duas contas suas, com até 3 dias de diferença, vira uma transferência só.
- **Importar fatura em JSON (só no iPhone):** a parcela com a data da compra original anda para o mês dela, e a soma é conferida com o total. "Parcelamento de fatura" vem desmarcado se o cartão já tem lançamentos, para a dívida não contar em dobro.
- **Importar contas, potes e agendados (só no iPhone):** o que tem o mesmo nome é atualizado, não duplicado; saldo de conta não muda. Pote existente atualiza só grupo, ícone válido e ordem (sem mudar gastos, distribuição, saldo, meta ou palavras), inclusive o pote de um empréstimo sem perder a ligação. Agendado com data que passou começa na próxima vez, sem lançar as antigas.
- **Lançar por texto:** o nome do lugar fica como foi escrito. Valor digitado à mão não é trocado pela frase.

### Começar no meio do mês

- O saldo inicial de uma conta tem data. O que é de antes dela já está no valor informado, então a importação deixa desmarcado. No mesmo dia, entra com aviso.
- No cartão, vale para as faturas informadas ao cadastrar e as anteriores. De uma compra parcelada em andamento, entram só as parcelas seguintes.
- Pagamento de fatura feito antes do começo do cartão entra como gasto, sem abater a dívida informada depois.
- Para ver o mês inteiro: conta com a data e o saldo do dia 1, cartão sem valor inicial, e importar extrato e faturas.

## 7. Crédito no cartão e ajustes

- Cartão com crédito a favor (você pagou a mais): o crédito abate as próximas faturas e não vira dinheiro livre; a reserva que sobrar aparece como "separados a mais", e você decide quando tirar.
- **Distribuir** segue a ordem de vencimento, com as faturas na mesma fila das outras contas.
- Ajuste em cartão muda a dívida, sem mexer no dinheiro livre.

## Contas divididas com outra pessoa (só no iPhone)

- Um gasto à vista, de um pote só, pode ter uma parte que outra pessoa devolve (`share`, `who`). A conta ou o cartão levam o valor inteiro; o pote conta só a sua parte.
- A outra parte sai do livre para distribuir até voltar. No cartão, ela também fica separada para a fatura.
- A devolução é uma renda ligada ao gasto (`payback`): volta para o livre e não conta como renda nova.
- **A receber:** o que falta de cada gasto. Sobra de uma devolução, e estornos, abatem os outros gastos da mesma pessoa.
- Um Pix recebido no valor exato devido (ou do total da pessoa), com "Pix"/"transferência" ou o nome dela no texto, já entra marcado como devolução no extrato e nos Atalhos.

- **Dinheiro de outra pessoa** (renda com `who`, opção "Pessoa"): paga o que ela deve, do mais antigo para o mais novo, e o resto fica guardado para as próximas contas dela. Não é renda, não entra no livre e aparece no Início em "Dinheiro de outras pessoas".

## Débito automático e dia útil (só no iPhone)

- **Débito automático do empréstimo** (`acc`, `next`): a parcela entra sozinha no vencimento ou no dia útil seguinte, uma vez por mês, a partir da próxima. O que a pessoa pagou antes não repete, e o que ela apagou não volta. Um gasto agendado no mesmo pote vale no lugar.
- **Todo mês em dia útil** (`nth`): o agendado mensal pode cair do 1º ao 10º dia útil. Escolher uma data desfaz.
- **Vai faltar na conta:** o Início avisa quando uma conta não terá saldo para o que sai dela em 7 dias, mesmo com o pote cheio, e oferece transferir.

## Início e Plano (só no iPhone)

- **Faltam** (no Plano, só ao distribuir): soma do que os potes pedem no mês (metas, agendados e o que está no vermelho) mais, no mês atual, o que falta separar para as faturas. Meses passados não mostram.
- **Potes negativos (separação conta vs. cartão):** no Plano, o pote que só passou no cartão fica em **"Sem dinheiro no pote"**, no fim, com o valor que vai para a fatura e sem sinal de menos (**"Gastou X de Y, no cartão"**, em que Y é a meta mensal). O gasto que saiu da conta aparece em alerta (**"Faltam R$ X"**), no grupo do pote. No caso misto, os dois avisos aparecem juntos.
- **Para distribuir maior que o saldo das contas:** explica **"Parte desse dinheiro já foi gasta. Cubra os potes negativos primeiro"** e oferece um botão para cobrir apenas os gastos que saíram da conta (`overCash`), sem cobrir `overCard`.
- **Nas contas hoje** (no Início): saldo das contas, sem os cartões.
- **Para distribuir negativo:** se algum pote tem dinheiro, o Plano oferece corrigir; se nenhum tem, são as contas que estão no vermelho e o app só explica.
- **A seguir** (no Início): tudo o que vence e o que está agendado para entrar em 31 dias, em ordem de data, com o dinheiro que paga cada conta (`Engine.outlook`).
  - Cada conta usa primeiro o dinheiro do próprio pote (na fatura, o separado para o cartão), depois o livre e, por fim, o que vai entrar. O mesmo dinheiro nunca paga duas contas, e o que está em outros potes não é usado.
  - No mesmo dia, o dinheiro entra antes de a conta sair. O que ficou sem dinheiro é completado pela próxima entrada, antes das contas seguintes; se isso só acontece depois do vencimento, a linha diz **"completa em"**.
  - Renda à espera de confirmação ("Já recebeu?") não conta. É só previsão: nada é distribuído antes de entrar.
  - Parcela de empréstimo vencida no mês e não paga continua na lista. Compra agendada no cartão só conta depois de lançada.
  - Com um plano salvo, a previsão segue o plano: o que foi destinado aos potes não paga contas.
- **Planejar o próximo dinheiro** (no Início, com renda agendada nos próximos 31 dias): abre o "Distribuir" antes de o dinheiro cair e guarda o destino (`settings.plan`; vai na cópia, e a web não usa).
  - Vale para o mês em que o primeiro dinheiro cai e soma tudo o que está agendado para entrar nele. A sugestão usa o orçamento como estará nesse dia, com as contas até lá lançadas; assim, o gasto no cartão do mês que terminou vai para a fatura e não volta para o pote.
  - Salvar não muda saldo, livre nem potes. Quando o dinheiro entra, o Início pede para distribuir, e só o toque distribui.
  - Se vier menos, o corte segue a ordem do Distribuir, do fim para o começo. Se vier mais, a diferença fica livre. O que não coube espera outra renda do mesmo mês; sem ela, o plano acaba. Plano de mês que passou não vale.
  - Renda de outra pessoa (`who`) não entra.
- **Com qual dinheiro e De onde vem** (na fatura atual): quanto já tem dinheiro, quanto depende do que vai entrar e quanto falta; e quanto é fatura anterior em aberto, parcela de antes, compra nova, crédito e pagamento. As partes somam o valor a pagar (`Engine.makeup`).
- **Empréstimos — botão "Paguei":** em Contas, na edição do empréstimo e em "A seguir", registra o pagamento da parcela como gasto no pote do empréstimo (somente a partir de conta bancária) e desconta exatamente 1 parcela sem contar duas vezes (o motor já calcula pelo gasto no pote). Bloqueia pagamento repetido no mesmo mês e avança eventual agendado recorrente daquele pote no mês.
- **Agendados** (em Movimentos): aparecem no mês em que caem, do atual em diante. Os que perguntam antes (`ask`) ficam visíveis no mês atual com **Sim**, **Ainda não** (quando ainda não foram adiados no dia) e **Mudar data**, inclusive após o vencimento.
- **Faturas no Plano:** só quando ainda falta separar dinheiro ou há atraso.
- **Pote fixado:** aparece no Início. Vai na cópia como `pinned`; a web não usa esse campo.

## Contas e dívidas (só no iPhone)

- **Saldo depois das faturas:** `contas − faturas atuais` (no lugar de "Patrimônio"). No topo da tela Contas aparecem `Em contas` e `Faturas atuais`. Empréstimos, parcelas futuras dos cartões e faturas parceladas aparecem só como informação e não entram nesse saldo.
- **Cartões (Fatura atual, Parcelas futuras e atraso):** `Fatura atual` mostra o valor a pagar agora (`toPay`). Quando há fatura vencida e não paga por inteiro, o cartão e a tela da fatura mostram **`venceu em dd/MM`** (igual ao Início e ao Plano) em vez do próximo vencimento. `Parcelas futuras` soma tudo o que está em aberto nas faturas depois da fatura atual — inclusive a fatura seguinte que já abriu quando a atual fechou (`Fatura atual + Parcelas futuras = total devido no cartão`).
- **Faturas parceladas:** seção informativa abaixo de Empréstimos em Contas, com uma linha por parcelamento de fatura (criado pelo app ou importado), mostrando quantas parcelas faltam depois da fatura atual, quando começou (**"Desde MM/AAAA"**), o mês final, o saldo restante e a barra de progresso; no título, o peso mensal (`R$ X por mês`). Compras parceladas comuns não entram, e a linha some quando acaba. Não soma no saldo depois das faturas.
- **Ocultar dívidas (botão de olho no topo de Contas):** esconde na tela, com `••••` (e `valor oculto` no VoiceOver), Empréstimos, Faturas parceladas (incluindo o peso mensal) e Parcelas futuras dos cartões, removendo as barras de progresso. **Saldo depois das faturas**, contas e faturas atuais continuam visíveis. Vale em todas as telas (inclusive Início e Análise), fica salvo no aparelho e não muda cálculos, avisos, exportação nem distribuição.


## Modo Envelopes (iPhone e Mac)

Escolhido em Configurações, na tela inicial ou no app do Mac; a preferência fica no aparelho e vai na cópia (`Phone.envelopesMode`). Os lançamentos são os mesmos do modo Potes, e o envelope é o mesmo pote (`Budget.cats`). Os limites ficam em `Budget.envelopes` e as provisões seletivas em `Budget.envelopeRollovers`.

- A pessoa diz quanto quer gastar no mês e divide em envelopes. É um plano: não distribui, não separa dinheiro e não precisa do dinheiro na conta. Dividir é opcional.
- **Regime Híbrido de Caixa de Fatura (Padrão Brasil):** gastos em dinheiro, Pix ou débito entram no mês da transação (`l.month`); gastos no cartão entram no mês de **vencimento da fatura** (`l.inv`, respeitando fechamento, meses curtos e dia útil sem alterar o mês lógico). Estornos de compras parceladas anulam cada parcela futura na fatura correspondente. Pagar a fatura, transferir, renda, saldo inicial e ajuste não contam como gasto.
- Ficam de fora do gasto por categoria o imposto da PJ e as parcelas de fatura parcelada (que entram no bloco **Já comprometido**).
- **Já comprometido e Máximo do mês (Ponte Híbrida ao Caixa):** o app cruza o saldo das contas incluídas no orçamento (excluindo contas marcadas como `offBudget`, dinheiro de terceiros e saldo acumulado de provisões) + rendas agendadas − faturas em aberto − fixos em conta para mostrar **Sobra após faturas**, **Já comprometido** (saldo anterior em aberto, parcelas de fatura parcelada, parcelas antigas e fixos/empréstimos) e o **Máximo do mês** seguro.
  - **Compensação de Pix planejado:** gastar no Pix dentro do limite do envelope não encolhe o máximo do mês; estouros ou gastos fora do plano reduzem a margem na hora.
  - **Regra assimétrica da sobra:** déficit aperta o máximo do mês; sobra positiva acima da renda (ou do piso de renda `settings.incomeFloor`) não infla o teto recorrente e fica protegida como **Sobra para sair do float**.
  - **Sem bloqueio do cartão:** se houver saldo anterior em aberto na fatura, ele já entra descontado no ciclo seguinte (contenção natural, sem travar lançamentos nem forçar o Modo Potes).
- **Provisões seletivas:** por padrão, todo envelope zera no dia 1º (*Zera todo mês*). Para despesas anuais/irregulares (IPVA, saúde, manutenção), a pessoa pode ligar *Acumula no próximo mês*: acumula apenas sobras positivas a partir do mês de ativação (`since`), sem retroatividade nem herança do Modo Potes. O saldo acumulado é descontado do caixa livre das faturas e avisa se faltar lastro em conta.
- **Antecipação e parcelamento:** compras parceladas no cartão podem ser antecipadas com desconto (encerrando parcelas futuras e trazendo o valor líquido para a fatura aberta atual, sem inflar renda); o parcelamento de fatura aceita entrada à vista (fica no ciclo atual) e abate primeiro faturas vencidas.
- **Fatura e Registrar:** "De onde vem" separa faturas parceladas/em aberto, parcelas antigas e compras novas (com % já comprometido) e mostra a **Cobertura de caixa** (saída do float). Ao registrar um gasto, o formulário exibe em altura fixa o saldo do envelope, o impacto nas contas / *Sobra após faturas* e o peso mensal de parcelas futuras.
- **Diagnóstico de 4 números:** disponível na tela inicial e em Configurações (*Qual modo escolher?*), sugere Potes ou Envelopes sem alterar nada sozinho.
- **Ainda posso gastar** = valor do mês − gasto do mês (descontado o que veio de provisão acumulada). No mês atual, mostra o **ritmo diário** (`max(0, ainda posso gastar com agendados) ÷ dias restantes`).
- **A seguir:** usa o dinheiro das contas do orçamento, menos o adiantado por outras pessoas e o saldo acumulado de provisões (`pooled: true`).
- **Cópia:** usa versão 2 sem envelopes, versão 3 com envelopes simples e versão 4 quando houver provisões seletivas, contas fora do orçamento ou piso de renda (continua lendo cópias v1, v2 e v3).
- Voltar para Potes não apaga nada (inclusive `target` e `essential` dos potes são preservados): o que foi gasto sem distribuir aparece como pote no negativo ou fatura sem dinheiro separado.
