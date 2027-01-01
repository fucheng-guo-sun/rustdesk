# characters that the layout does not have, on an X11 host
export W=$PWD/work; mkdir -p $W/src/lib $W/pkg $W/src/libs; cp files/* $W/src/lib/; cp -r ../libs/* $W/src/libs/; cp ../nightly.deb $W/pkg/; . files/lib.sh; O=$W/out
runner_tools python3-av python3-pil python3-numpy; mkdir -p pb; protoc --python_out=pb -I files files/message.proto
mk hst ubuntu:24.04; hr "$APT /pkg/nightly.deb xvfb openbox xdotool x11-xkb-utils x11-xserver-utils x11-utils dbus-x11 procps libgl1-mesa-dri libegl1 libgles2 python3-gi gir1.2-gtk-3.0 fonts-dejavu-core libvpx9 libaom3 libyuv0 libopus0 libpulse0 >/tmp/apt.log 2>&1; echo host-apt=\$?; cp \$(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so"; base hst :87
export RD_PW=$PW RD_HOST=$(ip hst); ctl() { PYTHONPATH=pb timeout 200 python3 files/wlctl.py "$@"; }
use() { hr "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); if [ $1 = nightly ]; then cp /root/nightly.so \$L; else cp /w/libs/$1.so \$L; fi; ldd \$L | grep 'not found'; sha256sum \$L | cut -c1-16"; }
run() { # <layout at the start of the server> <layout afterwards>
  hr 'pkill -x rustdesk; pkill -f "[e]ntry.py"; pkill -x openbox; pkill -x Xvfb; sleep 1; rm -f /tmp/.X87-lock; true'
  h "setsid Xvfb :87 -screen 0 1024x768x24 -fbdir /fb >/tmp/x.log 2>&1 </dev/null & sleep 2; dbus-daemon --session --fork --print-address > /tmp/bus"
  h "setxkbmap $1; setsid openbox >/dev/null 2>&1 </dev/null & sleep 1; setsid env LANG=C.UTF-8 rustdesk --server >/tmp/server.log 2>&1 </dev/null & sleep 7; setxkbmap $2; setsid python3 /w/lib/entry.py >> /tmp/entry.log 2>&1 </dev/null & sleep 3; pgrep -x rustdesk | tr '\n' ' '"; echo
  for how in tseq android seq; do case $how in tseq) n='translate mode';; android) n='one key per character';; seq) n='text';; esac
    h ': > /tmp/entry.log'; ctl $L "login; sleep 4; click 300 600; $how äöüÄÖÜ; $how ßéÉñÑжЖ; $how aB1€; sleep 1; close" | grep -vE "LOGIN ok|closed|video|PEERINFO"
    echo "  $L | server started with $1, now $2 | $n | sent äöüÄÖÜßéÉñÑжЖaB1€ | got $(h 'tail -1 /tmp/entry.log' | sed 's/^TEXT //')"
    h "xdotool key --delay 30 ctrl+a BackSpace"; done; }
for L in ${VARIANTS:-nightly tfc xdo}; do use $L; run us us; run us de; run de de; done
hr 'dpkg -l libxdo3 libgtk-3-0t64 | tail -2'; cp -r $O/* ../out/ 2>/dev/null
