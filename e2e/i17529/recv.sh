#!/bin/bash
# Issue 17529 e2e: the Linux host copies a PNG every 45 s; this macOS controller logs what lands on its pasteboard
# and pastes it into TextEdit.
set -u
SECRET=$1; ROOT=$2; OUT=$3; MODE=$4
mkdir -p "$OUT"
HOSTPW=$(sed -n 2p "$SECRET")
echo "$(sed -n 1p "$SECRET") i17529-host.test" | sudo tee -a /etc/hosts >/dev/null
ts() { python3 -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3])'; }
log() { echo "$(ts) $*" | tee -a "$OUT/timeline.txt"; }
pb() {
  osascript -l JavaScript -e '
ObjC.import("AppKit");
var p = $.NSPasteboard.generalPasteboard, items = p.pasteboardItems, r = ["change=" + p.changeCount, "items=" + items.count];
for (var i = 0; i < items.count; i++) {
  var t = items.objectAtIndex(i).types, a = [];
  for (var j = 0; j < t.count; j++) a.push(t.objectAtIndex(j).js);
  r.push("[" + a.join(",") + "]");
}
r.push("NSImage objects=" + p.readObjectsForClassesOptions($([$.NSImage]), $({})).count);
r.join(" ")' 2>&1
}
change() { osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSPasteboard.generalPasteboard.changeCount' 2>&1; }
has_image() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var p=$.NSPasteboard.generalPasteboard; (p.availableTypeFromArray($(["public.png","public.tiff"])).isNil() ? "no" : "yes")' 2>&1; }
paste_textedit() {
  osascript <<'OSA' 2>&1
tell application "TextEdit"
  activate
  make new document
end tell
delay 1.5
tell application "System Events" to keystroke "v" using command down
delay 2.5
tell application "TextEdit"
  set n to count of attachments of text of document 1
  close document 1 saving no
end tell
return "TextEdit attachments=" & n
OSA
}

C="$HOME/Library/Preferences/com.carriez.RustDesk"
mkdir -p "$C"
printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n" > "$C/RustDesk2.toml"
printf "[options]\nenable-check-update = 'N'\n" > "$C/RustDesk_local.toml"

log "== $MODE: connect"
printf "before-session" | pbcopy
"$ROOT/RustDesk.app/Contents/MacOS/RustDesk" --connect "i17529-host.test:31220" --password "$HOSTPW" > "$OUT/rustdesk.log" 2>&1 &
sleep 30
screencapture -x "$OUT/session.png" 2>/dev/null || true
last=$(change)
got=0
end=$((SECONDS + 240))
while [ $SECONDS -lt $end ] && [ $got -lt 2 ]; do
  c=$(change)
  if [ "$c" != "$last" ]; then
    last=$c
    sleep 1
    if [ "$(has_image)" = yes ]; then
      got=$((got + 1))
      log "== image $got: $(pb)"
      log "   $(paste_textedit)"
      screencapture -x "$OUT/image-$got.png" 2>/dev/null || true
      last=$(change)
    else
      log "   pasteboard changed: $(pb)"
    fi
  fi
  sleep 0.5
done
log "images seen: $got"
log "== send: copy text, then a screenshot, to the host"
printf "text-from-mac" | pbcopy
sleep 6
screencapture -c -x -R 100,100,320,200
log "   pasteboard: $(pb)"
sleep 10
osascript -e 'tell application "TextEdit" to quit saving no' >/dev/null 2>&1 || true
pkill -f RustDesk.app/Contents/MacOS/RustDesk
log done
