#!/bin/bash
# Abre o app no simulador, com dados fictícios, e salva uma foto de cada tela em fotos/.
# O simulador às vezes trava: todo comando tem limite de tempo e, se falhar, o simulador é reiniciado.
set -uo pipefail
app=$1 id=com.alexcastromd.alexmoney
limite() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }   # limite <segundos> <comando...>
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
all = [d for r, l in json.load(sys.stdin)["devices"].items() if "iOS-27" in r for d in l if d["name"].startswith("iPhone")]
print(next((d for d in all if d["name"].endswith("Pro")), all[0])["udid"])') || exit 1
mkdir -p fotos
trap 'limite 60 xcrun simctl shutdown "$phone"' EXIT   # solta a máquina para as fotos já tiradas subirem
cor=light

ligar() {
  for i in 1 2; do
    echo "$(date +%T) ligando o simulador ($i)"
    limite 300 xcrun simctl bootstatus "$phone" -b > /dev/null &&
      limite 120 xcrun simctl install "$phone" "$app" && {
        limite 30 xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
        limite 30 xcrun simctl ui "$phone" appearance "$cor"
        return 0
      }
    limite 60 xcrun simctl shutdown "$phone"
  done
  return 1
}
tirar() {   # arquivo, tela, segundos até a foto
  limite 60 xcrun simctl launch --terminate-running-process "$phone" "$id" ${2:+-tela "$2"} -AppleLanguages '(pt-BR)' -AppleLocale pt_BR || return 1
  sleep "$3"
  for i in 1 2 3; do
    limite 40 xcrun simctl io "$phone" screenshot "fotos/$1.png" 2> /dev/null || return 1
    [ "$(stat -f %z "fotos/$1.png")" -gt 150000 ] && return 0   # menor que isso é tela em branco: o app ainda está abrindo
    sleep 8
  done
  return 1
}
foto() {
  [ "$SECONDS" -gt 1260 ] && { echo "::warning::Sem tempo para a foto $1"; falhou=1; return; }   # termina antes do limite do GitHub
  echo "$(date +%T) $1"
  tirar "$1" "$2" "${3:-6}" && return
  echo "::warning::A foto $1 travou; reiniciando o simulador"
  limite 60 xcrun simctl shutdown "$phone"
  ligar && tirar "$1" "$2" 15 || { echo "::error::Sem a foto $1"; falhou=1; }
}

falhou=0
ligar || exit 1
foto inicio "" 20       # a primeira abertura é mais lenta
for t in mes movimentos contas analise fatura pote distribuir lancar cartao pagar editar-pote configuracoes guia-contas guia-potes guia-distribuir; do foto "$t" "$t"; done
cor=dark; limite 30 xcrun simctl ui "$phone" appearance dark
foto mes-escuro mes
foto pote-escuro pote
exit $falhou
