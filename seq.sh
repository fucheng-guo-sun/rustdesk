# whole strings (what the Android and iOS keyboards commit for a word or a phrase) on an X11 host, with and without a UTF-8 locale
export W=$PWD/work; mkdir -p $W/src/lib $W/pkg; cp files/* $W/src/lib/; cp ../nightly.deb $W/pkg/; . files/lib.sh; O=$W/out
runner_tools python3-av python3-pil python3-numpy; mkdir -p pb; protoc --python_out=pb -I files files/message.proto
mk hst ubuntu:24.04; hr "$APT /pkg/nightly.deb locales xvfb openbox xdotool x11-xkb-utils x11-xserver-utils x11-utils dbus-x11 procps libgl1-mesa-dri libegl1 libgles2 python3-gi gir1.2-gtk-3.0 fonts-dejavu-core >/tmp/apt.log 2>&1; echo host-apt=\$?; locale-gen en_US.UTF-8 | tail -1"; base hst :87
export RD_PW=$PW RD_HOST=$(ip hst); ctl() { PYTHONPATH=pb timeout 200 python3 files/wlctl.py "$@"; }
for V in 1.4.6 1.5.5; do get $V rustdesk-$V-x86_64.deb $V.deb; done
for V in 1.4.6 1.5.5 nightly; do [ $V = nightly ] && hr "dpkg -i --force-all /pkg/nightly.deb >/dev/null 2>&1" || hr "dpkg -i --force-all /pkg/$V.deb >/dev/null 2>&1"; h 'rustdesk --version'
for L in none en_US.UTF-8; do
  hr 'pkill -x rustdesk; pkill -f "[e]ntry.py"; pkill -x openbox; pkill -x Xvfb; sleep 1; rm -f /tmp/.X87-lock; true'
  h "setsid Xvfb :87 -screen 0 1024x768x24 -fbdir /fb >/tmp/x.log 2>&1 </dev/null & sleep 2; dbus-daemon --session --fork --print-address > /tmp/bus"
  h "$([ $L = none ] || echo "export LANG=$L;") setsid openbox >/dev/null 2>&1 </dev/null & sleep 1; $([ $L = none ] || echo "export LANG=$L;") setsid rustdesk --server >/tmp/server.log 2>&1 </dev/null & sleep 7; setsid python3 /w/lib/entry.py >> /tmp/entry.log 2>&1 </dev/null & sleep 3"
  echo "== $V, LANG=$L: $(h 'tr "\0" "\n" < /proc/$(pgrep -x rustdesk | head -1)/environ | grep LANG')"
  for s in hello äöü 你好吗 'aé€'; do h ': > /tmp/entry.log'; ctl s "login; sleep 4; click 300 600; seq $s; sleep 2; close" | grep -vE "LOGIN ok|closed|video|PEERINFO"
    echo "  string | sent $s | got $(h 'tail -1 /tmp/entry.log' | sed 's/^TEXT //')"; h "xdotool key --delay 30 ctrl+a BackSpace"; done
  h 'grep -iE "multi|invalid|locale" /tmp/server.log | sort | uniq -c'; done; done
