#!/bin/bash
# TEMPORÁRIO: medição. Um simulador zerado e dois religados, com os widgets congelados.
ID=com.alexcastromd.alexmoney; A=build/Build/Products/Debug-iphonesimulator/Alexmoney.app; T0=$SECONDS
h() { echo "@@ $((SECONDS-T0))s carga $(sysctl -n vm.loadavg) | $*"; }
sudo mdutil -a -i off > /dev/null 2>&1
sudo xcode-select -s "$(ls -d /Applications/Xcode_26*.app | grep -vi beta | sort -V | tail -1)"
h compilar
xcodebuild build -project ios/Alexmoney.xcodeproj -scheme Alexmoney -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO IPHONEOS_DEPLOYMENT_TARGET=26.1 SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG FOTOS26' ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO > build.log 2>&1 || grep error: build.log
h compilou; pkill -f 'XCBBuildService|SWBBuildService'
read -r RT ROOT < <(xcrun simctl list runtimes -j | python3 -c '
import json,sys
r=[r for r in json.load(sys.stdin)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]]
x=max(r,key=lambda r:[int(x) for x in r["version"].split(".")]); print(x["identifier"], x["runtimeRoot"])')
( cd "$ROOT"; find System usr -name '*chrono*' -maxdepth 6 2>/dev/null | head -20 )
U=$(xcrun simctl create Fotos "iPhone 17 Pro" "$RT")
congelar() {   # serviços que só atrapalham: parados (não mortos, senão o sistema abre outros); widgets que já abriram: encerrados
  while :; do
    pkill -STOP -x 'chronod|mediaanalysisd|photoanalysisd|healthd|healthappd|searchd|suggestd|newsd|assistantd|apsd|mobileassetd|spotlightknowledged|knowledgeconstructiond|intelligenceplatformd|triald' 2>/dev/null
    pkill -KILL -f 'RuntimeRoot/Applications/.*\.appex/' 2>/dev/null
    sleep .3
  done
}
rodada() {
  echo "@@ ---- $1"; T0=$SECONDS; h ligar
  congelar & k=$!
  xcrun simctl boot "$U"; h pedido
  ( perl -e 'alarm 400; exec @ARGV' xcrun simctl bootstatus "$U" > "bs-$1"; h "   bootstatus terminou" ) & b=$!
  [ $1 = zerado-esperando ] && wait $b
  for i in 1 2 3 4 5 6; do perl -e 'alarm 120; exec @ARGV' xcrun simctl install "$U" $A && break; sleep 2; done; h instalou
  P=$(xcrun simctl get_app_container "$U" $ID data)/Documents/pronto; rm -f "$P"
  for i in 1 2 3 4 5 6; do perl -e 'alarm 120; exec @ARGV' xcrun simctl launch --terminate-running-process "$U" $ID -fotos mes,pote,lancar,contas,fatura -AppleLanguages '(pt-BR)' -AppleLocale pt_BR && break; sleep 2; done; h abriu
  for t in 1 2 3 4 5; do for i in $(seq 300); do [ -s "$P" ] && break; sleep .2; done; n=$(cat "$P"); xcrun simctl io "$U" screenshot "$1-$n.png" >/dev/null 2>&1; rm -f "$P"; h "foto $n"; done
  ps -Aro pcpu,rss,stat,comm | head -12 | sed -E 's#/Library.*RuntimeRoot##' | cut -c1-130
  tail -3 "bs-$1"
  kill $k $b 2>/dev/null; pkill -CONT -f RuntimeRoot
  perl -e 'alarm 90; exec @ARGV' xcrun simctl shutdown "$U"; h desligou
  du -sh ~/Library/Developer/CoreSimulator/Devices/$U
  for i in $(seq 24); do [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt 25 ] && break; sleep 5; done
}
rodada zerado
rodada religado
rodada religado-de-novo
exit 0
