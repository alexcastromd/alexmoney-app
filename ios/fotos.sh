#!/bin/bash
# Fotografa as telas do app no simulador, com dados fictícios, e salva em fotos/.
#   ios/fotos.sh <Alexmoney.app>      TELAS="mes pote" limita às telas pedidas
#   ios/fotos.sh --lista              nomes de todas as telas, na ordem
#   ios/fotos.sh --conferir           só confere se os nomes em TELAS existem
# O app abre uma vez só: ele troca de tela, avisa pelo arquivo Documents/pronto e espera a foto (PhotoTour, em RootView.swift).
set -uo pipefail
id=com.alexcastromd.alexmoney
telas="inicio mes movimentos contas analise fatura pote distribuir cobrir corrigir reserva virada lancar conta cartao pagar editar-pote configuracoes guia-contas guia-cartoes guia-potes guia-distribuir mes-escuro pote-escuro envelopes-inicio envelopes envelopes-escuro envelope envelopes-definir"
[ "${1:-}" = --lista ] && { echo "$telas"; exit 0; }
pedidas=$(tr -s ', \t\n' ' ' <<< "${TELAS:-}" | sed 's/^ //; s/ $//')
if [ -n "$pedidas" ]; then
  set -f                                          # um * digitado no campo não vira nome de arquivo
  for t in $pedidas; do case " $telas " in *" $t "*) ;; *) echo "::error::Não existe a tela \"$t\". As telas são: $telas"; exit 1 ;; esac; done
  set +f
  telas=$pedidas
fi
[ "${1:-}" = --conferir ] && { echo "Telas: $telas"; exit 0; }
limite() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }   # limite <segundos> <comando...>
hora() { echo "$(date +%T) $*"; }
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
by = {tuple(map(int, r.split("iOS-")[1].split("-"))): l for r, l in json.load(sys.stdin)["devices"].items() if "iOS-" in r}
all = [d for v in sorted(by, reverse=True) for d in by[v] if v >= (26, 1) and d["name"].startswith("iPhone")]      # o iOS mais novo da máquina
print(next((d for d in all if d["name"].endswith("Pro")), all[0])["udid"])') || exit 1

app=$1
mkdir -p fotos

# Ligar junto com a compilação trava a máquina do GitHub: aqui o que sobrou do Xcode já pode sair da memória.
pkill -f 'XCBBuildService|SWBBuildService' 2> /dev/null
# Ligar leva uns 4 minutos nesta máquina. Desligar no meio faz recomeçar do zero, então o limite é largo.
hora ligando o simulador
limite 600 xcrun simctl bootstatus "$phone" -b > /dev/null || { echo "::error::O simulador não ligou em 10 minutos"; exit 1; }
hora instalando
limite 180 xcrun simctl install "$phone" "$app" || { echo "::error::O app não instalou"; exit 1; }
limite 30 xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
pronto=$(limite 30 xcrun simctl get_app_container "$phone" "$id" data)/Documents/pronto

# O que a máquina e o app faziam na hora em que parou: diz se a culpa é de uma tela ou do simulador.
diagnostico() {
  hora "parou antes de: ${1%%,*}"
  uptime
  limite 20 ps -Aro pid,pcpu,rss,etime,comm | head -8 | cut -c1-150
  pid=$(pgrep -x Alexmoney | head -1)
  if [ -z "$pid" ]; then echo "O app não está aberto: fechou sozinho ou não abriu"
  else limite 40 sample "$pid" 2 -mayDie 2> /dev/null | sed -n '/Call graph/,/Total number/p' | head -90 | cut -c1-220; fi
  find ~/Library/Logs/DiagnosticReports -name 'Alexmoney*' -mmin -10 2> /dev/null | head -1 | while read -r f; do echo "Relatório: $f"; head -c 6000 "$f"; echo; done
}

# App com mais de 1,5 GB trava a máquina inteira, e com ela o registro e as fotos: mostra o que ele fazia e encerra antes disso.
( while sleep 2; do
    pid=$(pgrep -x Alexmoney | head -1); [ -z "$pid" ] && continue
    mem=$(ps -o rss= -p "$pid" | tr -d ' ')
    if [ "${mem:-0}" -gt 1500000 ]; then hora "::warning::O app passou de 1,5 GB ($mem KB)"; limite 10 sample "$pid" 1 -mayDie 2> /dev/null | sed -n '/Call graph/,/Total number/p' | head -90 | cut -c1-220; kill -9 "$pid"; fi
  done ) & vigia=$!
trap 'kill $vigia 2> /dev/null' EXIT

for vez in 1 2 3 4; do
  faltam=$(for t in $telas; do [ -s "fotos/$t.png" ] || echo "$t"; done)
  [ $vez -gt 1 ] && faltam=$(tail -n +2 <<< "$faltam"; head -1 <<< "$faltam")      # a que travou vai para o fim e não segura as outras
  faltam=$(echo "$faltam" | sed '/^$/d' | paste -sd, -)
  [ -z "$faltam" ] && break
  [ $SECONDS -gt 1080 ] && { hora 'acabou o tempo'; break; }      # sobra tempo para guardar o que já saiu
  rm -f "$pronto"
  hora "abrindo o app: $faltam"
  limite 180 xcrun simctl launch --terminate-running-process "$phone" "$id" -fotos "$faltam" -AppleLanguages '(pt-BR)' -AppleLocale pt_BR || { diagnostico "$faltam"; continue; }
  espera=$SECONDS; tela= prazo=150                # a primeira tela demora mais, com a máquina ainda ocupada
  while [ $((SECONDS - espera)) -lt $prazo ] && [ $SECONDS -lt 1080 ]; do      # sem tela nova no prazo, o app travou
    [ -s "$pronto" ] || { sleep 0.1; continue; }
    tela=$(cat "$pronto")
    [ "$tela" = fim ] && break
    limite 40 xcrun simctl io "$phone" screenshot "fotos/$tela.png" > /dev/null 2>&1 && hora "$tela" || { rm -f "fotos/$tela.png"; echo "::warning::A foto $tela falhou"; }
    rm -f "$pronto"                               # o app segue para a próxima
    espera=$SECONDS prazo=60
  done
  [ "$tela" = fim ] || diagnostico "$(for t in ${faltam//,/ }; do [ -s "fotos/$t.png" ] || echo "$t"; done | paste -sd, -)"
done

falhou=0
for t in $telas; do [ -s "fotos/$t.png" ] || { echo "::error::Sem a foto $t"; falhou=1; }; done
hora fim
limite 30 xcrun simctl shutdown "$phone"
exit $falhou
