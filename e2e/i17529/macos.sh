#!/bin/bash
# Issue 17529 e2e: copy an image on a macOS controller; the Linux hosts log their CLIPBOARD targets.
set -u
SECRET=$1; ROOT=$2; OUT=$3
mkdir -p "$OUT"
HOSTPW=$(sed -n 2p "$SECRET")
echo "$(sed -n 1p "$SECRET") i17529-host.test" | sudo tee -a /etc/hosts >/dev/null
ts() { python3 -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3])'; }
log() { echo "$(ts) $*" | tee -a "$OUT/timeline.txt"; }
types() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var p=$.NSPasteboard.generalPasteboard; var t=p.types; var r=[]; for (var i=0;i<t.count;i++){ var n=t.objectAtIndex(i).js; var d=p.dataForType(n); r.push(n+"="+(d.isNil()?"nil":d.length)); } r.join(" ")' 2>&1; }
pngsha() { osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSPasteboard.generalPasteboard.dataForType("public.png").writeToFileAtomically("/tmp/i17529.png", true)' >/dev/null 2>&1; shasum -a 256 /tmp/i17529.png | cut -c1-16; }

C="$HOME/Library/Preferences/com.carriez.RustDesk"
mkdir -p "$C"
printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n" > "$C/RustDesk2.toml"
printf "[options]\nenable-check-update = 'N'\n" > "$C/RustDesk_local.toml"

session() {
  name=$1; port=$2
  log "== $name: connect"
  "$ROOT/RustDesk.app/Contents/MacOS/RustDesk" --connect "i17529-host.test:$port" --password "$HOSTPW" > "$OUT/rustdesk-$name.log" 2>&1 &
  sleep 30
  screencapture -x "$OUT/$name-session.png" 2>/dev/null || true
  for n in 1 2; do
    printf "text-before-$name-$n" | pbcopy
    sleep 6
    log "== $name: copy screenshot $n"
    screencapture -c -x -R "$((100 * n)),100,320,200"
    log "   pasteboard: $(types)"
    log "   public.png sha256: $(pngsha)"
    sleep 10
  done
  log "== $name: copy text"
  printf "text-after-$name" | pbcopy
  sleep 6
  pkill -f RustDesk.app/Contents/MacOS/RustDesk
  sleep 5
}
session base 31218
session fix 31219
log done
