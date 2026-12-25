#!/bin/bash
# Issue 17828 on macOS: where RustDesk puts its main window when the saved frame has its title bar
# above a display that sits lower than the primary one. Window bounds are CoreGraphics global
# coordinates (y grows downwards from the top of the primary display), the space window_manager
# saves the main window position in. Throwaway.
set -u
APP=$1; OUT=$2
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT/shots"
BIN="$APP/Contents/MacOS/RustDesk"
C="$HOME/Library/Preferences/com.carriez.RustDesk"
VD="$OUT/vdisplay"
UI_PID=

log() { echo "$*" | tee -a "$OUT/results.txt"; }

clang -fobjc-arc -framework AppKit -framework CoreGraphics -framework Foundation "$HERE/vdisplay.m" -o "$VD" || exit 1

killall_rd() {
  for p in $(pgrep -f "$BIN"); do kill -9 "$p" 2>/dev/null; done
  sleep 2
}

seed() { # x y w h
  rm -rf "$C"; mkdir -p "$C"
  printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n" > "$C/RustDesk2.toml"
  printf "[options]\nenable-check-update = 'N'\n\n[ui_flutter]\nwm_Main = '{\"width\":%s.0,\"height\":%s.0,\"offsetWidth\":%s.0,\"offsetHeight\":%s.0,\"isMaximized\":false,\"isFullscreen\":false}'\n" "$3" "$4" "$1" "$2" > "$C/RustDesk_local.toml"
}

win() {
  "$VD" windows "$UI_PID" | awk '$NF=="onscreen=1"{split($2,a,"=");split($3,b,"=");split($4,c,"=");split($5,d,"=");
    if (c[2]*d[2]>best){best=c[2]*d[2];r=a[2]" "b[2]" "c[2]" "d[2]}} END{print r}'
}

run() { # name x y
  killall_rd
  seed "$2" "$3" 640 480
  "$VD" cursor $((PW / 2)) $((PH / 2)) > /dev/null
  "$BIN" >> "$OUT/rustdesk-stdout.log" 2>&1 &
  UI_PID=$!
  W=
  for _ in $(seq 90); do W=$(win); [ -n "$W" ] && break; sleep 1; done
  sleep 6
  W=$(win)
  screencapture -x "$OUT/shots/$1-d1.png" "$OUT/shots/$1-d2.png" 2>/dev/null
  log "$1 | saved=($2,$3 640x480) | window=(${W:-none})"
  killall_rd
}

log "macOS $(sw_vers -productVersion) $(uname -m), $(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
VW=1024; VH=768
"$VD" create $VW $VH "$OUT/vid" >> "$OUT/vdisplay.log" 2>&1 &
VD_PID=$!
for _ in $(seq 30); do [ -s "$OUT/vid" ] && break; sleep 1; done
VID=$(cat "$OUT/vid" 2>/dev/null)
[ -n "$VID" ] || { log "virtual display did not start"; cat "$OUT/vdisplay.log"; exit 1; }
sleep 3
# The second display left of the primary one and 300 px lower.
"$VD" placexy "$VID" -$VW 300 || exit 1
sleep 4
"$VD" screens | while IFS= read -r l; do log "   $l"; done
read -r PW PH < <("$VD" screens | awk '/\(main\)/{for(i=1;i<=NF;i++){split($i,a,"=");v[a[1]]=a[2]}; print v["w"], v["h"]}')
read -r VX VY < <("$VD" screens | awk -v id="$VID" '$1=="cg" && $3==id":"{for(i=1;i<=NF;i++){split($i,a,"=");v[a[1]]=a[2]}; print v["x"], v["y"]}')
log "second display origin: ${VX:-?},${VY:-?}"
[ -n "${VY:-}" ] && [ "$VY" -ge 100 ] || { log "the second display is not lower than the primary one"; kill $VD_PID; exit 1; }

# The reported case: the top of the window is 200 px above the left display.
run titlebar-above-left-display $((VX + 100)) $((VY - 200))
# 40 px above: the whole title bar (28 px) is still off the display.
run titlebar-40px-above-left-display $((VX + 100)) $((VY - 40))
# Ordinary case.
run on-left-display $((VX + 100)) $((VY + 50))

kill $VD_PID 2>/dev/null
log "done"
