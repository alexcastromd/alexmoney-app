#!/bin/bash
# TEMPORÁRIO: medição. medir.sh <curta|longa|junto>
D="$HOME/simulador"; ID=com.alexcastromd.alexmoney; A=build/Build/Products/Debug-iphonesimulator/Alexmoney.app; T0=$SECONDS
h() { echo "@@ $((SECONDS-T0))s carga $(sysctl -n vm.loadavg) | $*"; }
sudo mdutil -a -i off > /dev/null 2>&1
sudo xcode-select -s "$(ls -d /Applications/Xcode_26*.app | grep -vi beta | sort -V | tail -1)"
compilar() { xcodebuild build -project ios/Alexmoney.xcodeproj -scheme Alexmoney -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO IPHONEOS_DEPLOYMENT_TARGET=26.1 SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG FOTOS26' ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO > build.log 2>&1 || grep error: build.log; h compilou; pkill -f 'XCBBuildService|SWBBuildService'; }
h inicio
[ $1 = junto ] && { compilar & c=$!; } || compilar
xcrun simctl help boot
read -r RT ROOT < <(xcrun simctl list runtimes -j | python3 -c '
import json,sys
r=[r for r in json.load(sys.stdin)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]]
x=max(r,key=lambda r:[int(x) for x in r["version"].split(".")]); print(x["identifier"], x["runtimeRoot"])')
U=$(xcrun simctl create Fotos "iPhone 17 Pro" "$RT"); echo "$RT $U $ROOT"
ls "$ROOT/System/Library/LaunchDaemons" "$ROOT/System/Library/LaunchAgents" 2>/dev/null | sed 's/\.plist$//' | grep '^com' | sort -u > jobs; wc -l jobs; paste -sd' ' jobs | fold -w 280
if [ $1 = curta ]; then R='^com\.apple\.(chronod|mediaanalysisd|photoanalysisd|healthd|apsd|searchd|assistantd|newsd|suggestd|spotlight.*|corespotlight.*)$'
else R='chrono|health|news|photo|mediaanalysis|suggest|siri|assistant|spotlight|search|apsd|cal(acc|endar)|remind|cloud|bird|itunes|appstore|maps|navd|weather|stocks|homed|passd|wallet|tips|game|fitness|sleep|screentime|duet|proactive|knowledge|intelligence|translation|voice|speech|findmy|icloud|diagnostic|analytics|biome|podcast|music|mobileasset|triald|parsec|geod|contacts|ident|imagent|imtransfer|sharing|rapport|Safari'; fi
J=$(grep -E "$R" jobs | sed 's/^/--disabledJob=/'); echo "$J" | wc -l
h ligar; xcrun simctl boot "$U" $J; h pedido
perl -e 'alarm 600; exec @ARGV' xcrun simctl bootstatus "$U" | tail -4; h ligou
[ $1 = junto ] && wait $c
xcrun simctl install "$U" $A; h instalou
P=$(xcrun simctl get_app_container "$U" $ID data)/Documents/pronto
perl -e 'alarm 240; exec @ARGV' xcrun simctl launch "$U" $ID -fotos mes,pote,lancar,contas,fatura -AppleLanguages '(pt-BR)' -AppleLocale pt_BR; h abriu
for t in 1 2 3 4 5; do for i in $(seq 400); do [ -s "$P" ] && break; sleep .2; done; n=$(cat "$P"); xcrun simctl io "$U" screenshot "$n.png" >/dev/null 2>&1; rm -f "$P"; h "foto $n"; done
ps -Aro pcpu,rss,comm | head -14 | sed -E 's#/Library.*RuntimeRoot##' | cut -c1-150
exit 0
