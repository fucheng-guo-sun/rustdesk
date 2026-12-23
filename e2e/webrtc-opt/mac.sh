#!/bin/bash
# WebRTC fork pin bump, runner e2e on macOS. The host (`--server`) and the controller are the same user on
# one runner and meet through a temporary rendezvous/relay server. The last scenarios connect to a Linux host
# elsewhere. Prints no ID, address or password; everything else goes to <out>, which leaves the runner
# encrypted.
#   mac.sh <RustDesk.app.zip of the PR> <1.5.5 dmg> <secret.txt> <out dir> [sha256 of the Linux host's file] [tag]
set -u
PRZIP=$1; OLDDMG=$2; SECRET=$3; OUT=$4; XSHA=${5:-}; TAG=${6:-mac}
HERE=$(cd "$(dirname "$0")" && pwd)
W=/tmp/e2ewo
DATA=$W/data
C="$HOME/Library/Preferences/com.carriez.RustDesk"
L="$HOME/Library/Logs/RustDesk"
PRBIN=/Applications/RustDesk.app/Contents/MacOS/RustDesk
OLDBIN=$W/old/RustDesk.app/Contents/MacOS/RustDesk
INP=$W/inp
FAIL=0
HOSTBIN=$PRBIN
mkdir -p "$OUT" "$W/old" "$DATA/src" "$DATA/ctl" "$DATA/host"
{ read -r IP; read -r KEY; read -r XID; read -r XPW; } < "$SECRET"
PW=$(openssl rand -hex 8)
ID=$(python3 -c 'import random; print(random.SystemRandom().randrange(100000000, 999999999))')
echo "::add-mask::$PW"; echo "::add-mask::$ID"
TID=$ID; TPW=$PW; TPLATFORM='Mac OS'

log() { echo "$(date -u +%H:%M:%S) $*" | tee -a "$OUT/timeline.txt"; }
res() { log "RESULT $1 $2: $3"; [ "$1" = FAIL ] && FAIL=1; return 0; }
verdict() { if [ "$1" = "$2" ]; then echo PASS; else echo FAIL; fi; }
shot() { screencapture -x "$OUT/$1.png" 2>/dev/null || log "   (screencapture failed)"; }
label() { case $1 in "$PRBIN") echo PR ;; *) echo 1.5.5 ;; esac; }
now() { python3 -c 'import time; print("%.2f" % time.time())'; }
since() { python3 -c 'import sys, time; print("%.1f" % (time.time() - float(sys.argv[1])))' "$1"; }
sha() { if [ -f "$1" ]; then shasum -a 256 "$1" | cut -d' ' -f1; else echo missing; fi; }
hostlogs() { cat "$L"/server/*.log 2>/dev/null; }
ctllogs() { find "$L" -name '*.log' -not -path '*/server/*' -not -path '*/cm/*' -exec cat {} + 2>/dev/null; }
hcount() { hostlogs | grep -c -- "$1"; }
ccount() { ctllogs | grep -c -- "$1"; }
confirmed() { grep -q '^key_confirmed = true' "$C/RustDesk.toml" 2>/dev/null; }
procs() { ps -axo pid=,command= | grep "/Contents/MacOS/RustDesk" | grep -v grep; }
hostpids() { procs | grep -E -- '--(server|cm|tray)' | awk '{print $1}'; }
ctlpids() { procs | grep -v -E -- '--(server|cm|tray)' | awk '{print $1}'; }
hostalive() { procs | grep -q -- '--server'; }
# CPU seconds used so far by every RustDesk process.
cpusecs() {
  ps -axo time=,command= | grep "/Contents/MacOS/RustDesk" | grep -v grep | awk '
    { n = split($1, t, ":"); s += (n == 3) ? t[1] * 3600 + t[2] * 60 + t[3] : t[1] * 60 + t[2] } END { printf "%.1f\n", s }'
}
memmb() { local s=0 p r; for p in "$@"; do r=$(ps -o rss= -p "$p" 2>/dev/null | tr -d ' '); s=$((s + ${r:-0})); done; echo $((s / 1024)); }
# Controller-side log counters: TCP UDP Relay WebRTC video lost nojobs pcclosed.
snap() {
  local t
  for t in TCP UDP Relay WebRTC; do printf '%s ' "$(ccount "used to establish $t connection")"; done
  printf '%s ' "$(ccount 'Received first video frame')"
  printf '%s ' "$(ctllogs | grep -c -E 'Reset by the peer|Peer stopped answering|peer connection state: (disconnected|failed)')"
  printf '%s ' "$(ccount 'meta: TransferSerde { write_jobs: \[\], read_jobs: \[\] }')"
  printf '%s\n' "$(ccount 'peer connection state: closed')"
}
field() { echo "$1" | cut -d' ' -f"$2"; }
typ() { # typ <snapshot before>: transports logged since
  local s1 i=1 t out=
  s1=$(snap)
  for t in TCP UDP Relay WebRTC; do [ "$(field "$s1" $i)" -gt "$(field "$1" $i)" ] && out="$out$t "; i=$((i + 1)); done
  out=${out% }; echo "${out:-none}"
}

# Make the controller's window the key window with a click on its title bar, which the session does not
# forward. Pointer moves and Cmd+W only reach the key window; on the runner Finder stays in front otherwise.
activate() {
  local w; w=$("$INP" win $(ctlpids)); [ -z "$w" ] && return 1
  set -- $w
  "$INP" click $(($1 + $3 / 2)) $(($2 + 14)); sleep 1
}
killctl() { local p; for p in $(ctlpids); do kill -9 "$p" 2>/dev/null; done; sleep 2; }
killhost() { local p; for p in $(hostpids); do kill -9 "$p" 2>/dev/null; done; sleep 3; }
# closectl <secs>: close the controller's window as a user would (Cmd+W). Sets CLOSED to gone (its processes
# ended), window-closed (the window went away, the process stays) or window-open (the key did not close it).
closectl() {
  local p s0; s0=$(snap)
  p=$(ctlpids | head -1)
  [ -n "$p" ] && osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $p) to true" > /dev/null 2>&1
  sleep 1
  activate
  # the red button of the title bar, as a user closes a window; Cmd+W as a second try
  local w n=0; w=$("$INP" win $(ctlpids))
  if [ -n "$w" ]; then set -- "$1" $w; "$INP" click $(($2 + 14)) $(($3 + 14)); fi
  CLOSED=window-open
  for _ in $(seq $(($1 * 2))); do
    if [ -z "$(ctlpids)" ]; then CLOSED=gone; return 0; fi
    n=$((n + 1)); [ $n = 10 ] && "$INP" cmdw
    sleep 0.5
  done
  if [ -z "$("$INP" win $(ctlpids))" ] || [ "$(field "$(snap)" 8)" -gt "$(field "$s0" 8)" ]; then CLOSED=window-closed; fi
}
# starthost <bin>: start `--server` and wait until the rendezvous server has answered it.
starthost() {
  local l0; l0=$(hcount 'Latency of')
  nohup "$1" --server >> "$OUT/server-stdout.log" 2>&1 &
  HOSTBIN=$1
  for _ in $(seq 90); do
    if [ "$(hcount 'Latency of')" -gt "$l0" ] && confirmed; then sleep 5; return 0; fi
    sleep 1
  done
  return 1
}
restarthost() { killctl; killhost; starthost "$1" || log "   the $(label "$1") host did not come back"; }
transport() {
  case $1 in
  tcp) printf "[options]\n" > "$C/RustDesk_local.toml" ;;
  webrtc) printf "[options]\nenable-webrtc = 'Y'\nenable-udp-punch = 'N'\nenable-ipv6-punch = 'N'\nenable-tcp-punch = 'N'\n" > "$C/RustDesk_local.toml" ;;
  esac
  # a session started with --relay stores force-always-relay for the peer; start every transport without it
  rm -f "$C/peers/"*.toml
}
startctl() { # startctl <bin> <connect|file-transfer> [extra args]
  local bin=$1 mode=$2; shift 2
  "$bin" "--$mode" "$TID" --password "$TPW" "$@" >> "$W/controller-stdout.log" 2>&1 &
}
# attempt <shot name> <bin> <secs> [extra args]: a remote-desktop session; sets A_OUT, A_TYP. KEEP=1 leaves
# the controller running, REST is the pause after closing it.
attempt() {
  local name=$1 bin=$2 secs=$3; shift 3
  local s0; s0=$(snap)
  log "== $name: $(label "$bin") controller connects${*:+ ($*)}"
  startctl "$bin" connect "$@"
  A_OUT=none
  for _ in $(seq "$secs"); do
    sleep 1
    if [ "$(ccount 'Received first video frame')" -gt "$(field "$s0" 5)" ]; then A_OUT=video; break; fi
  done
  A_TYP=$(typ "$s0")
  sleep 4
  shot "$name"
  if [ "${KEEP:-0}" != 1 ]; then killctl; sleep "${REST:-12}"; fi
  log "   outcome=$A_OUT transport=$A_TYP"
}
session_ok() { # session_ok <result name> [required transport]
  local v=PASS
  [ "$A_OUT" = video ] || v=FAIL
  [ -n "${2:-}" ] && [ "$A_TYP" != "$2" ] && v=FAIL
  res $v "$1" "outcome=$A_OUT transport=$A_TYP"
}
# Put the pointer inside the session window. The session sends the move to the host, which is this same
# desktop, so the host moves the pointer to the remote position of that point: the pointer does not stay.
pointer_check() { # pointer_check <result name> <yes|no: a session is open>
  local w cx=500 cy=400 x y p moved=no detail= d
  if [ "$2" = yes ]; then
    activate
    w=$("$INP" win $(ctlpids))
    if [ -z "$w" ]; then res FAIL "$1" "no controller window"; return; fi
    set -- "$1" "$2" $w
    cx=$(($3 + $5 / 2)); cy=$(($4 + $6 / 2 + 30))
  fi
  for d in "0 0" "70 40" "-90 30"; do
    x=$((cx + ${d% *})); y=$((cy + ${d#* }))
    "$INP" move $x $y; sleep 0.3; "$INP" move $((x + 1)) $y
    sleep 1.5
    p=$("$INP" pos)
    detail="${detail}placed ($((x + 1)),$y) found (${p% *},${p#* }); "
    if [ $(( ${p% *} - x - 1 )) -gt 4 ] || [ $(( x + 1 - ${p% *} )) -gt 4 ] || [ $(( ${p#* } - y )) -gt 4 ] || [ $(( y - ${p#* } )) -gt 4 ]; then moved=yes; break; fi
  done
  if [ "${WARMUP:-0}" = 1 ]; then res INFO "$1" "pointer moved by the host: $moved; $detail"
  else res "$(verdict $moved "$2")" "$1" "pointer moved by the host: $moved; $detail"; fi
}
# The file-transfer window starts a saved job by itself when the peer file holds one with auto_start.
seed_job() { # seed_job <down|up> <path on the host> <path on the controller>
  mkdir -p "$C/peers"
  python3 - "$1" "$2" "$3" "$TPLATFORM" > "$C/peers/$TID.toml" <<'PY'
import json, sys
d, remote, local, platform = sys.argv[1:5]
job = json.dumps({"id": 1, "remote": remote, "to": local, "show_hidden": False, "file_num": 0,
                  "is_remote": d == "down", "auto_start": True}, separators=(",", ":"))
print("[info]\nusername = 'u'\nhostname = 'h'\nplatform = '%s'\n\n[transfer]\n%s = ['%s']" % (
    platform, "write_jobs" if d == "down" else "read_jobs", job))
PY
}
# xfer <result name> <bin> <down|up> <MiB> [extra arg]: one file through a file-transfer session.
#   down = host -> controller, up = controller -> host.
#   CUT = kill-ctl | close-ctl | kill-host ends the session CUT_AFTER s after the first data arrived.
#   WANT = required transport.
xfer() {
  local name=$1 bin=$2 dir=$3 mb=$4 extra=${5:-}
  local cut=${CUT:-} want=${WANT:-} src=$DATA/src/f$mb.bin dst s0 cpu0 t0= t1= peak=0 m used secs rate same ok text part c1 c2 alive
  CUT=; WANT=
  if [ "$dir" = down ]; then dst="$DATA/ctl/x.bin"; else dst="$DATA/host/x.bin"; fi
  rm -f "$dst" "$dst.download" "$dst.digest"
  killctl
  if [ "$dir" = down ]; then seed_job down "$src" "$dst"; else seed_job up "$dst" "$src"; fi
  s0=$(snap); cpu0=$(cpusecs)
  log "== $name: $(label "$bin") controller, $dir $mb MiB $extra $cut"
  startctl "$bin" file-transfer $extra
  for _ in $(seq 2100); do
    sleep 0.2
    if [ -z "$t0" ] && [ -f "$dst.download" ]; then t0=$(now); fi
    if [ -f "$dst" ]; then t1=$(now); [ -z "$t0" ] && t0=$t1; break; fi
    if [ -n "$cut" ] && [ -n "$t0" ] && [ "$(since "$t0" | cut -d. -f1)" -ge "${CUT_AFTER:-4}" ]; then break; fi
    m=$(memmb $(hostpids)); [ "$m" -gt "$peak" ] && peak=$m
  done
  used=$(typ "$s0")
  if [ -n "$cut" ]; then
    part=0; [ -f "$dst.download" ] && part=$(( $(stat -f %z "$dst.download") / 1048576 ))
    ok=yes; text="transport=$used, $part MiB had arrived; "
    if [ -z "$t0" ] || [ -n "$t1" ]; then ok=no; text="${text}the transfer was not under way at the cut; "; fi
    case $cut in
    kill-ctl) killctl; text="${text}controller killed; " ;;
    close-ctl)
      closectl 20
      case $CLOSED in
      gone) text="${text}controller window closed, its processes ended within 20 s; " ;;
      window-closed) text="${text}controller window closed, the session ended, the process stays; " ;;
      *) ok=skip; text="${text}Cmd+W did not close the controller window on this runner, so this case did not run; " ;;
      esac
      killctl ;;
    kill-host)
      c1=$(field "$s0" 6); killhost
      for _ in $(seq 40); do [ "$(field "$(snap)" 6)" -gt "$c1" ] && break; sleep 1; done
      alive=no; [ -n "$(ctlpids)" ] && alive=yes
      text="${text}host killed; the controller logged the lost connection within 40 s: $([ "$(field "$(snap)" 6)" -gt "$c1" ] && echo yes || echo no); controller still running: $alive; "
      [ $alive = yes ] || ok=no
      killctl
      starthost "$HOSTBIN" || { ok=no; text="${text}the host did not come back; "; } ;;
    esac
    if [ "$cut" != kill-host ]; then
      sleep 8
      alive=no; hostalive && alive=yes
      c1=$(cpusecs); sleep 5; c2=$(cpusecs)
      [ $alive = yes ] || ok=no
      text="${text}host still running: $alive; CPU of all RustDesk processes in the next 5 s: $(python3 -c "print(round($c2 - $c1, 1))") s; "
    fi
    rm -f "$dst" "$dst.download" "$dst.digest"
    case $ok in yes) res PASS "$name" "$text" ;; skip) res INFO "$name" "$text" ;; *) res FAIL "$name" "$text" ;; esac
    return
  fi
  c2=$(cpusecs); sleep 1
  same=no; [ -n "$t1" ] && [ "$(sha "$dst")" = "$(sha "$src")" ] && same=yes
  secs=-1; rate=0
  if [ -n "$t1" ]; then
    secs=$(python3 -c "print(round($t1 - $t0, 1))")
    rate=$(python3 -c "d = $t1 - $t0; print(round($mb * 1.048576 / d, 1) if d > 0 else 0)")
  fi
  killctl; sleep 6
  ok=$same; [ -n "$want" ] && [ "$used" != "$want" ] && ok=no
  res "$(verdict $ok yes)" "$name" "arrived=$([ -n "$t1" ] && echo yes || echo no) sha256 equal=$same transport=$used, $secs s, $rate MB/s, CPU of all RustDesk processes $(python3 -c "print(round($c2 - $cpu0, 1))") s, host memory peak $peak MB"
  rm -f "$dst"
}

log "macOS $(sw_vers -productVersion) $(uname -m), $(sysctl -n hw.ncpu) CPUs"
log "screen: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -i resolution | head -1 | tr -s ' ')"
swiftc -O -o "$INP" "$HERE/inp.swift" 2> "$OUT/swiftc.log" || res FAIL setup "the input helper did not compile"
ditto -x -k "$PRZIP" /Applications
mnt=$(hdiutil attach -nobrowse -readonly "$OLDDMG" | awk -F'\t' '/\/Volumes\//{print $NF}' | tail -1)
ditto "$mnt/RustDesk.app" "$W/old/RustDesk.app"
hdiutil detach "$mnt" > /dev/null
log "PR build: $(defaults read /Applications/RustDesk.app/Contents/Info.plist CFBundleShortVersionString), zip sha256 $(shasum -a 256 "$PRZIP" | cut -c1-16)"
log "release: $(defaults read "$W/old/RustDesk.app/Contents/Info.plist" CFBundleShortVersionString), dmg sha256 $(shasum -a 256 "$OLDDMG" | cut -c1-16)"
for mb in 24 64 256 1024; do head -c $((mb * 1048576)) /dev/urandom > "$DATA/src/f$mb.bin"; done
log "test files written; free space: $(df -h "$W" | awk 'NR==2{print $4}')"

rm -rf "$C" "$L"; mkdir -p "$C"
printf "id = '%s'\npassword = '%s'\n" "$ID" "$PW" > "$C/RustDesk.toml"
cat > "$C/RustDesk2.toml" <<EOF
[options]
custom-rendezvous-server = '$IP:41116'
relay-server = '$IP:41117'
key = '$KEY'
enable-hwcodec = 'N'
enable-lan-discovery = 'N'
enable-check-update = 'N'
approve-mode = 'password'
verification-method = 'use-permanent-password'
allow-hide-cm = 'Y'
EOF
printf "[options]\nshow_quality_monitor = 'Y'\n" > "$C/RustDesk_default.toml"
transport tcp

if starthost "$PRBIN"; then
  res PASS "0 registration" "the PR host registered with the rendezvous server"
else
  res FAIL "0 registration" "the PR host did not register with the rendezvous server"
fi
pointer_check "0b pointer without a session (control)" no

# Transports other than WebRTC: unchanged code, checked for sanity.
attempt 01-default "$PRBIN" 60
session_ok "1a default transport, PR controller -> PR host"
xfer "1b default transport, file host -> controller" "$PRBIN" down 64
xfer "1c default transport, file controller -> host" "$PRBIN" up 64
attempt 02-relay "$PRBIN" 60 --relay
session_ok "2a forced relay, PR controller -> PR host" Relay
WANT=Relay xfer "2b forced relay, file host -> controller" "$PRBIN" down 64 --relay
WANT=Relay xfer "2c forced relay, file controller -> host" "$PRBIN" up 64 --relay

transport webrtc
restarthost "$PRBIN"
KEEP=1 attempt 03-webrtc "$PRBIN" 60
session_ok "3a WebRTC, PR controller -> PR host" WebRTC
# The first input an unsigned build receives on a runner is lost (macOS asks about it once): send some, wait.
WARMUP=1 pointer_check "3b0 first input after the host's start (not judged)" yes
sleep 12
pointer_check "3b WebRTC, pointer input reaches the host" yes
shot 03-webrtc-after-input
killctl; sleep 12

WANT=WebRTC xfer "4a WebRTC, file host -> controller" "$PRBIN" down 256
WANT=WebRTC xfer "4b WebRTC, file controller -> host" "$PRBIN" up 256
WANT=WebRTC xfer "4c WebRTC, file host -> controller, second run" "$PRBIN" down 256
WANT=WebRTC xfer "4d WebRTC, file controller -> host, second run" "$PRBIN" up 256

CUT=kill-ctl xfer "5a WebRTC, controller killed while the host sends" "$PRBIN" down 1024
CUT=close-ctl xfer "5b WebRTC, controller closed while it sends" "$PRBIN" up 1024
CUT=close-ctl xfer "5c WebRTC, controller closed while the host sends" "$PRBIN" down 1024
CUT=kill-ctl xfer "5d WebRTC, controller killed while it sends" "$PRBIN" up 1024
CUT=kill-host xfer "5e WebRTC, host killed while it sends" "$PRBIN" down 1024
CUT=kill-host xfer "5f WebRTC, host killed while the controller sends" "$PRBIN" up 1024
WANT=WebRTC xfer "5g WebRTC, file host -> controller after the interrupted ones" "$PRBIN" down 64

good=0; typs=; m0=$(memmb $(hostpids))
for i in 1 2 3 4 5 6 7 8 9 10; do
  KEEP=1 attempt "06-cycle-$(printf %02d $i)" "$PRBIN" 60
  [ "$A_OUT" = video ] && [ "$A_TYP" = WebRTC ] && good=$((good + 1))
  typs="$typs$A_TYP,"
  [ $((i % 2)) = 1 ] && closectl 15
  killctl; sleep 10
done
res "$(verdict $good 10)" "6 WebRTC, 10 connect/disconnect cycles" "$good of 10 reached video over WebRTC (transports: ${typs%,}); host memory $m0 MB before, $(memmb $(hostpids)) MB after"

KEEP=1 attempt 07-long-start "$PRBIN" 60
s0=$(snap); alive=yes; c0=$(cpusecs); t0=$(now)
for i in 1 2 3 4 5 6 7 8 9 10 11; do
  sleep 60
  if [ -z "$(ctlpids)" ] || ! hostalive; then alive=no; fi
  log "   minute $i: controller running $([ -n "$(ctlpids)" ] && echo yes || echo no), host running $(hostalive && echo yes || echo no), connections lost $(( $(field "$(snap)" 6) - $(field "$s0" 6) )), host $(memmb $(hostpids)) MB, controller $(memmb $(ctlpids)) MB, CPU $(python3 -c "print(round($(cpusecs) - $c0))") s"
done
lost=$(( $(field "$(snap)" 6) - $(field "$s0" 6) ))
v=FAIL; [ "$A_OUT" = video ] && [ "$A_TYP" = WebRTC ] && [ $alive = yes ] && [ "$lost" = 0 ] && v=PASS
res $v "7a WebRTC, session of 11 minutes" "start outcome=$A_OUT transport=$A_TYP; both ends running throughout: $alive; lost-connection lines in the controller log: $lost; $(python3 -c "print(round(float($(since "$t0")) / 60, 1))") min"
pointer_check "7b WebRTC, pointer input after 11 minutes" yes
shot 07-long-end
killctl; sleep 12

attempt 08-old-to-pr "$OLDBIN" 60
session_ok "8a WebRTC, 1.5.5 controller -> PR host" WebRTC
WANT=WebRTC xfer "8b WebRTC, 1.5.5 controller, file host -> controller" "$OLDBIN" down 64
WANT=WebRTC xfer "8c WebRTC, 1.5.5 controller, file controller -> host" "$OLDBIN" up 64
restarthost "$OLDBIN"
attempt 09-pr-to-old "$PRBIN" 60
session_ok "9a WebRTC, PR controller -> 1.5.5 host" WebRTC
WANT=WebRTC xfer "9b WebRTC, 1.5.5 host, file host -> controller" "$PRBIN" down 64
WANT=WebRTC xfer "9c WebRTC, 1.5.5 host, file controller -> host" "$PRBIN" up 64
restarthost "$PRBIN"

# A Linux host on another machine, across the internet. The host logs the keys it receives and keeps the
# uploaded file; both are checked there.
if [ -n "${XID:-}" ]; then
  TID=$XID; TPW=$XPW; TPLATFORM=Linux
  KEEP=1 attempt 10-linux-host "$PRBIN" 90
  session_ok "10a WebRTC, PR controller -> Linux host across the internet" WebRTC
  w=$("$INP" win $(ctlpids))
  if [ -n "$w" ]; then
    set -- $w
    cx=$(($1 + $3 / 2)); cy=$(($2 + $4 / 2))
    "$INP" move $cx $cy; sleep 1; "$INP" click $cx $cy; sleep 2
    log "   typing 20 keys from $(date -u +%H:%M:%S)"
    for k in 0 1 2 3 5 4 38 40 37 0 1 2 3 5 4 38 40 37 0 1; do "$INP" key $k; sleep 0.24; done
    log "   typed 20 keys until $(date -u +%H:%M:%S)"
    res INFO "10b keys typed into the session" "20 key presses and one click sent; the count that arrived is read from the host"
  else
    res FAIL "10b keys typed into the session" "no controller window"
  fi
  sleep 2; shot 10-linux-host-after-keys
  killctl; sleep 8

  dst="$DATA/ctl/x-down.bin"; rm -f "$dst" "$dst.download" "$dst.digest"
  seed_job down /work/data/x24.bin "$dst"
  s0=$(snap); t0=; t1=
  startctl "$PRBIN" file-transfer
  for _ in $(seq 1500); do
    sleep 0.2
    if [ -z "$t0" ] && [ -f "$dst.download" ]; then t0=$(now); fi
    if [ -f "$dst" ]; then t1=$(now); [ -z "$t0" ] && t0=$t1; break; fi
  done
  used=$(typ "$s0"); sleep 1
  secs=-1; [ -n "$t1" ] && secs=$(python3 -c "print(round($t1 - $t0, 1))")
  same=no; [ -n "$t1" ] && [ "$(sha "$dst")" = "$XSHA" ] && same=yes
  killctl; sleep 6
  v=FAIL; [ $same = yes ] && [ "$used" = WebRTC ] && v=PASS
  res $v "10c WebRTC, file Linux host -> controller across the internet" "arrived=$([ -n "$t1" ] && echo yes || echo no) sha256 equal=$same transport=$used, 24 MiB in $secs s"

  src="$DATA/src/f24.bin"
  seed_job up "/home/ubuntu/recv/$TAG-up.bin" "$src"
  s0=$(snap)
  startctl "$PRBIN" file-transfer
  wait=$(python3 -c "print(max(40, int(max($secs, 0) * 4 + 20)))")
  sleep "$wait"
  used=$(typ "$s0")
  closectl 20; killctl; sleep 3
  nojobs=no; [ "$(field "$(snap)" 7)" -gt "$(field "$s0" 7)" ] && nojobs=yes
  v=PASS; [ "$used" = WebRTC ] || v=FAIL
  [ $nojobs = yes ] || [ "$CLOSED" = window-open ] || v=FAIL
  res $v "10d WebRTC, file controller -> Linux host across the internet" "transport=$used; after $wait s the controller had no unfinished job: $nojobs (window close: $CLOSED); source sha256 $(sha "$src"); the received file is checked on the host"
  TID=$ID; TPW=$PW; TPLATFORM='Mac OS'
fi

killctl; killhost
cp -R "$L" "$OUT/rustdesk-log" 2>/dev/null
log "done, failed=$FAIL"
exit $FAIL
