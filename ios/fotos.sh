#!/bin/bash
# Fotografa as telas do app no simulador, com dados fictícios, e salva em fotos/.
#   ios/fotos.sh ligar        começa a ligar o simulador e volta na hora; ele termina de ligar enquanto o app compila
#   ios/fotos.sh <Alexmoney.app>
# O app abre uma vez só: ele troca de tela, avisa pelo arquivo Documents/pronto e espera a foto (PhotoTour, em RootView.swift).
set -uo pipefail
id=com.alexcastromd.alexmoney
telas="inicio mes movimentos contas analise fatura pote distribuir lancar cartao pagar editar-pote configuracoes guia-contas guia-potes guia-distribuir mes-escuro pote-escuro"
limite() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }   # limite <segundos> <comando...>
hora() { echo "$(date +%T) $*"; }
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
all = [d for r, l in json.load(sys.stdin)["devices"].items() if "iOS-27" in r for d in l if d["name"].startswith("iPhone")]
print(next((d for d in all if d["name"].endswith("Pro")), all[0])["udid"])') || exit 1

if [ "$1" = ligar ]; then xcrun simctl boot "$phone"; exit; fi
app=$1
mkdir -p fotos

# Ligar leva uns 4 minutos nesta máquina. Desligar no meio faz recomeçar do zero, então o limite é largo.
hora esperando o simulador
limite 480 xcrun simctl bootstatus "$phone" -b > /dev/null || { echo "::error::O simulador não ligou em 8 minutos"; exit 1; }
hora instalando
limite 180 xcrun simctl install "$phone" "$app" || { echo "::error::O app não instalou"; exit 1; }
limite 30 xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
pronto=$(limite 30 xcrun simctl get_app_container "$phone" "$id" data)/Documents/pronto

for vez in 1 2; do
  faltam=$(for t in $telas; do [ -s "fotos/$t.png" ] || echo "$t"; done | paste -sd, -)
  [ -z "$faltam" ] && break
  rm -f "$pronto"
  hora "abrindo o app: $faltam"
  limite 90 xcrun simctl launch --terminate-running-process "$phone" "$id" -fotos "$faltam" -AppleLanguages '(pt-BR)' -AppleLocale pt_BR || continue
  espera=$SECONDS
  while [ $((SECONDS - espera)) -lt 60 ]; do      # sem tela nova em 60 s, o app travou
    [ -s "$pronto" ] || { sleep 0.1; continue; }
    tela=$(cat "$pronto")
    [ "$tela" = fim ] && break
    limite 40 xcrun simctl io "$phone" screenshot "fotos/$tela.png" > /dev/null 2>&1 && hora "$tela" || { rm -f "fotos/$tela.png"; echo "::warning::A foto $tela falhou"; }
    rm -f "$pronto"                               # o app segue para a próxima
    espera=$SECONDS
  done
done

falhou=0
for t in $telas; do [ -s "fotos/$t.png" ] || { echo "::error::Sem a foto $t"; falhou=1; }; done
hora fim
limite 30 xcrun simctl shutdown "$phone"
exit $falhou
