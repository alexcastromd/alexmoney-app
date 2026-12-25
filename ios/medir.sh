#!/bin/bash
# TEMPORÁRIO: medição. medir.sh preparar|usar
D=/Library/Developer/CoreSimulator/Caches; S="$HOME/simulador"; ID=com.alexcastromd.alexmoney
A=build/Build/Products/Debug-iphonesimulator/Alexmoney.app
h() { echo "@@ $(date +%T) carga $(sysctl -n vm.loadavg) | $*"; }
s() { xcrun simctl --set "$S" "$@"; }
lim() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
ver() { sudo du -sh "$S" $D/dyld/*/* 2>/dev/null; df -h / | tail -1; }
abrir() {
  h "ligar $1"; lim 600 xcrun simctl --set "$S" bootstatus "$U" -b | tail -3; h "ligou $1"
  s install "$U" $A; h "instalou $1"
  P=$(s get_app_container "$U" $ID data)/Documents/pronto; rm -f "$P"
  lim 240 xcrun simctl --set "$S" launch --terminate-running-process "$U" $ID -fotos mes,pote,contas; h "abriu $1"
  for t in 1 2 3; do for i in $(seq 600); do [ -s "$P" ] && break; sleep .2; done; n=$(cat "$P"); s io "$U" screenshot "$1-$n.png" >/dev/null 2>&1; rm -f "$P"; h "foto $n"; done
  ps -Aro pcpu,rss,comm | head -9 | cut -c1-20,150-260
}
sudo mdutil -a -i off > /dev/null 2>&1
if [ $1 = preparar ]; then
  xcrun simctl runtime help 2>&1 | grep -n -i -A8 dyld
  read -r RT DT < <(xcrun simctl list runtimes -j | python3 -c '
import json,sys
r=[r for r in json.load(sys.stdin)["runtimes"] if r["identifier"].split(".")[-1].startswith("iOS") and r["isAvailable"]]
r.sort(key=lambda r:[int(x) for x in r["version"].split(".")],reverse=True)
for x in r:
  d=[t for t in x["supportedDeviceTypes"] if t["name"].startswith("iPhone") and t["name"].endswith(" Pro")]
  if d: print(x["identifier"], d[-1]["identifier"]); break')
  mkdir -p "$S"; U=$(s create Fotos "$DT" "$RT"); echo "$RT $DT $U"; echo "$U" > "$S/udid"
  ver; abrir 1; s shutdown "$U"; h desligou1; ver
  abrir 2; s shutdown "$U"; h desligou2; ver
  h zip; sudo tar -C / -cf - "${S#/}" "${D#/}/dyld" 2>/dev/null | zstd -q -T0 -3 > sim.tar.zst; ls -lh sim.tar.zst; h zipfim
else
  h restaurar; zstd -dc sim.tar.zst | sudo tar -C / -xpf -; h restaurou; ver
  U=$(cat "$S/udid"); sudo pkill -f CoreSimulatorService; sleep 1; s list devices | tail -3
  abrir 3
fi
exit 0
