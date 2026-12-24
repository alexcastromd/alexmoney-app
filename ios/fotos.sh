#!/bin/bash
# Abre o app no simulador, com dados fictícios, e salva uma foto de cada tela em fotos/.
set -euo pipefail
app=$1 id=com.alexcastromd.alexmoney
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
all = [d for r, l in json.load(sys.stdin)["devices"].items() if "iOS-27" in r for d in l if d["name"].startswith("iPhone")]
print(next((d for d in all if d["name"].endswith("Pro")), all[0])["udid"])')
xcrun simctl bootstatus "$phone" -b
xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
xcrun simctl install "$phone" "$app"
mkdir -p fotos
foto() {   # nome do arquivo, tela
  xcrun simctl launch --terminate-running-process "$phone" "$id" ${2:+-tela "$2"} -AppleLanguages '(pt-BR)' -AppleLocale pt_BR
  sleep 6
  xcrun simctl io "$phone" screenshot "fotos/$1.png"
}
foto 0-inicio ""
sleep 4; foto 0-inicio ""       # a primeira abertura é mais lenta
for t in mes movimentos contas analise fatura pote distribuir lancar; do foto "$t" "$t"; done
xcrun simctl ui "$phone" appearance dark
foto mes-escuro mes
foto pote-escuro pote
