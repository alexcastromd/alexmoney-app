#!/bin/bash
# Recebe os arquivos alterados, um por linha, e responde quais telas fotografar. Nada na resposta: nenhuma tela mudou.
#   git diff --name-only origin/main...HEAD | ios/telas.sh
# Arquivo do app que não está aqui (Theme, Components, Finance, núcleo...) aparece em todo lugar: fotografa tudo.
todas=$("$(dirname "$0")/fotos.sh" --lista)
telas=
while read -r arquivo; do
  case $arquivo in
    */AccountsView.swift) telas="$telas contas conta cartao" ;;
    */AnalysisView.swift) telas="$telas analise" ;;
    */GuideView.swift) telas="$telas guia-contas guia-cartoes guia-potes guia-distribuir" ;;
    */InvoiceView.swift) telas="$telas fatura" ;;
    */LogView.swift) telas="$telas movimentos" ;;
    */MonthView.swift) telas="$telas mes virada fatura mes-escuro" ;;
    */PotSheet.swift) telas="$telas pote distribuir cobrir corrigir reserva editar-pote pote-escuro" ;;
    */SettingsView.swift) telas="$telas configuracoes" ;;
    */TxForm.swift) telas="$telas lancar pagar" ;;
    */ImportSheet.swift | ios/AlexmoneyCore/Tests/*) ;;      # sem foto
    ios/Alexmoney/* | ios/AlexmoneyCore/* | ios/Alexmoney.xcodeproj/* | ios/Info.plist) echo "$todas"; exit ;;
  esac
done
for t in $todas; do case " $telas " in *" $t "*) echo "$t" ;; esac; done | paste -sd' ' -
