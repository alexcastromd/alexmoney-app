# Comparativo de Modos: Potes vs. Envelopes

Este documento complementa [AGENTS.md](../AGENTS.md) e [REGRAS.md](REGRAS.md), servindo de mapa rápido de paridade funcional e de organização dos arquivos.

## Matriz de paridade (iPhone)

| Recurso | Modo Potes | Modo Envelopes |
| --- | --- | --- |
| Guia inicial | 7 etapas (termina em Distribuir) | 6 etapas (termina em Seus envelopes e já cria o plano) |
| Tela de boas-vindas | `Jar`s + texto de potes | Seletor `Potes / Envelopes` + `MiniEnvelope`s + texto de envelopes |
| Faixa no Início | "Nas contas hoje" | "Ainda posso gastar" + ritmo diário (`~/dia`) + barra compacta ("Nas contas hoje" · "Sobra após faturas") + Plano vs. Máximo do mês e Já comprometido |
| Virada do mês (dias 1–10) | Sobra nos potes / estouros no livre e no cartão | Planejado vs. gasto / economizou ou passou / quantos envelopes no limite |
| Plano do próximo dinheiro | `IncomePlanSheet` (antes de cair) | Não se aplica (Envelopes ancora o teto pelo caixa + rendas agendadas sem distribuir) |
| Alertas em "O que fazer agora" | Sem pote, negativo, potes passam do dinheiro, contas, atraso, sem metas | Plano acima do máximo, conta que vence antes da entrada, provisões sem lastro, envelopes acima do limite, conferência pendente, atraso, sem envelope |
| Fixados no Início | Grade 3 colunas com `Jar` | Grade 3 colunas com `MiniEnvelope` |
| Aba principal | `MonthView` ("Plano") com grupos recolhíveis, filtros e menu | `EnvelopesView` ("Envelopes") com Máximo do mês, Já comprometido, grupos recolhíveis, provisões acumuladas, barras de progresso e filtros |
| Edição de 1 item | `PotSheet` (distribuir, mover, adiar meta, repor) | `EnvelopeSheet` (editar limite com chips, seletor *Zera todo mês / Acumula no próximo mês*, agendados, histórico 6m) |
| Planejar o mês inteiro | `AssignSheet` + `DistributeSheet` (sugestões) | `EnvelopePlanSheet` (referência do Máximo do mês, piso de renda opcional, agrupado e 5 presets) |
| Criar / editar categoria | `PotForm` (meta, total, essencial) | `PotForm` adaptado (limite mensal, oculta meta e essencial preservando os dados) |
| Organizar categorias | `PotsOrganizer` (`Jar`, "Potes e grupos") | `PotsOrganizer` (`MiniEnvelope`, "Envelopes e grupos") |
| Lançamento (`TxForm`) | Mostra saldo disponível do pote / "dinheiro livre" | Preview duplo instantâneo (envelope + Contas/Após faturas + peso futuro de parcelas) e Antecipar parcelas |
| Fatura (`InvoiceView`) | Água de reserva, "Separar", dívida sem reserva | Sem reserva/separação; "De onde vem" em 3 faixas (% comprometido) + "Cobertura de caixa" (saída do float) |
| Estatísticas (`AnalysisView`) | Metas vs. renda | Plano de envelopes vs. renda, limite na linha do mês e `RuleMark` no gráfico de 6 meses |
| Atalhos / Siri | `spokenFree` / `spokenBalance` com pote | `spokenFree` / `spokenBalance` com envelope (informa quando não há limite) |
| Previsão (`Engine.outlook`) | Respeita reservas e plano de renda | `pooled: true` (contas do orçamento − terceiros − provisões acumuladas) |
| Diagnóstico | `DiagnosticSheet` (4 números, opcional) | `DiagnosticSheet` (4 números, opcional, não-destrutivo) |
| App Mac (`mac/`) | `PlanView` (Potes) | Seletor Potes/Envelopes na barra lateral + `PlanView` com limites, provisões e contexto de caixa |
| Cópia (`Backup`) | Versão 2 (ou 3/4 conforme recursos), `Phone.envelopesMode` | Versão 3 ou 4 (com provisões, `offBudget` ou `incomeFloor`), `Phone.envelopesMode = true` |

## Mapa de arquivos

### `[Modo Potes]`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/IncomePlan.swift`
- `ios/Alexmoney/MonthView.swift`
- `ios/Alexmoney/PotSheet.swift` — `PotSheet`, `CoverSheet`, `DistributeSheet`, `IncomePlanSheet` (nota: `PotForm` no mesmo arquivo é `[Compartilhado]` e se adapta ao modo)

### `[Modo Envelopes]`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Envelopes.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/EnvelopesBridge.swift`
- `ios/AlexmoneyCore/Tests/AlexmoneyCoreTests/EnvelopesTests.swift`
- `ios/AlexmoneyCore/Tests/AlexmoneyCoreTests/EnvelopesBridgeTests.swift`
- `ios/Alexmoney/EnvelopesView.swift`
- `ios/Alexmoney/EnvelopeSheets.swift` (inclui `EnvelopeSheet`, `EnvelopePlanSheet`, `DiagnosticSheet` e `AnticipateSheet`)

### `[Compartilhado: Potes e Envelopes]`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Engine.swift` (atenção: `Engine.Envelope` é do Modo Potes)
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Models.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Guide.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Backup.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Outlook.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/History.swift`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/SyncMerge.swift`
- `ios/Alexmoney/Theme.swift` (`AppMode` e paleta por modo)
- `ios/Alexmoney/AppModel.swift`
- `ios/Alexmoney/RootView.swift`
- `ios/Alexmoney/HomeView.swift`
- `ios/Alexmoney/GuideView.swift`
- `ios/Alexmoney/LogView.swift`
- `ios/Alexmoney/TxForm.swift`
- `ios/Alexmoney/InvoiceView.swift`
- `ios/Alexmoney/AnalysisView.swift`
- `ios/Alexmoney/PotsOrganizer.swift`
- `ios/Alexmoney/SettingsView.swift`
- `ios/Alexmoney/Components.swift`
- `ios/Alexmoney/Shortcuts.swift`
