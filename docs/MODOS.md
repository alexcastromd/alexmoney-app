# Comparativo de Modos: Potes vs. Envelopes

Este documento complementa [AGENTS.md](../AGENTS.md) e [REGRAS.md](REGRAS.md), servindo de mapa rápido de paridade funcional e de organização dos arquivos.

## Matriz de paridade (iPhone)

| Recurso | Modo Potes | Modo Envelopes |
| --- | --- | --- |
| Guia inicial | 7 etapas (termina em Distribuir) | 6 etapas (termina em Seus envelopes e já cria o plano) |
| Tela de boas-vindas | `Jar`s + texto de potes | Seletor `Potes / Envelopes` + `MiniEnvelope`s + texto de envelopes |
| Faixa no Início | "Nas contas hoje" | "Ainda posso gastar" + ritmo diário (`~/dia`) + "Nas contas hoje" / "Sobra após faturas", faturas e "Já comprometido" |
| Virada do mês (dias 1–10) | Sobra nos potes / estouros no livre e no cartão | Planejado vs. gasto / economizou ou passou / quantos envelopes no limite |
| Plano do próximo dinheiro | `IncomePlanSheet` (antes de cair) | Não se aplica (Envelopes não depende do dinheiro já estar na conta) |
| Alertas em "O que fazer agora" | Sem pote, negativo, potes passam do dinheiro, contas, atraso, sem metas | Envelopes que passaram do limite, contas, atraso, sem envelope |
| Fixados no Início | Grade 3 colunas com `Jar` | Grade 3 colunas com `MiniEnvelope` |
| Aba principal | `MonthView` ("Plano") com grupos recolhíveis, filtros e menu | `EnvelopesView` ("Envelopes") com "Já comprometido", grupos recolhíveis, barras de progresso, filtros e menu |
| Edição de 1 item | `PotSheet` (distribuir, mover, adiar meta, repor) | `EnvelopeSheet` (editar limite direto com chips de média/mês passado/comprometido, agendados, histórico 6m) |
| Planejar o mês inteiro | `AssignSheet` + `DistributeSheet` (sugestões) | `EnvelopePlanSheet` (agrupado, dicas de referência e 5 presets: sugestão, mês passado, média 3m, comprometido, zerar) |
| Criar / editar categoria | `PotForm` (meta, total, essencial) | `PotForm` adaptado (limite mensal, oculta meta e essencial preservando os dados) |
| Organizar categorias | `PotsOrganizer` (`Jar`, "Potes e grupos") | `PotsOrganizer` (`MiniEnvelope`, "Envelopes e grupos") |
| Lançamento (`TxForm`) | Mostra saldo disponível do pote / "dinheiro livre" | Mostra restante do envelope no mês da fatura (cartão) ou da compra (conta) |
| Fatura (`InvoiceView`) | Água de reserva, "Separar", dívida sem reserva | Sem reserva/separação; "Com qual dinheiro" e "De onde vem" em 3 faixas (`% já comprometido`) |
| App Mac (`mac/`) | `PlanView` (Potes) | Seletor Potes/Envelopes na barra lateral + `PlanView` com limites e "Já comprometido" |
| Estatísticas (`AnalysisView`) | Metas vs. renda | Plano de envelopes vs. renda, limite na linha do mês e `RuleMark` no gráfico de 6 meses |
| Atalhos / Siri | `spokenFree` / `spokenBalance` com pote | `spokenFree` / `spokenBalance` com envelope (informa quando não há limite) |
| Previsão (`Engine.outlook`) | Respeita reservas e plano de renda | `pooled: true` (usa todo o saldo das contas junto) |
| Cópia (`Backup`) | Versão 2 (ou 3 se houver envelopes), `Phone.envelopesMode` | Versão 3, `Phone.envelopesMode = true` |

## Mapa de arquivos

### `[Modo Potes]`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/IncomePlan.swift`
- `ios/Alexmoney/MonthView.swift`
- `ios/Alexmoney/PotSheet.swift` — `PotSheet`, `CoverSheet`, `DistributeSheet`, `IncomePlanSheet` (nota: `PotForm` no mesmo arquivo é `[Compartilhado]` e se adapta ao modo)

### `[Modo Envelopes]`
- `ios/AlexmoneyCore/Sources/AlexmoneyCore/Envelopes.swift`
- `ios/AlexmoneyCore/Tests/AlexmoneyCoreTests/EnvelopesTests.swift`
- `ios/Alexmoney/EnvelopesView.swift`
- `ios/Alexmoney/EnvelopeSheets.swift`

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
