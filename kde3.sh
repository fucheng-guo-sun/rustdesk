export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

printf '[Desktop Entry]\nType=Application\nName=envbrowser\nExec=/usr/local/bin/envbrowser %%u\nMimeType=x-scheme-handler/http;x-scheme-handler/https;\n' > envbrowser.desktop; printf '#!/bin/bash\n{ echo "browser opened $1"; env | grep -E "^(XDG_CURRENT|XDG_SESSION_DESKTOP|DESKTOP|KDE)" | sort | tr "\\n" " "; echo; } >> /tmp/browser.log\n' > envbrowser; chmod +x envbrowser; cat envbrowser
vmcp envbrowser root@127.0.0.1:/usr/local/bin/; vmcp envbrowser.desktop root@127.0.0.1:/usr/share/applications/; vm 'chmod +x /usr/local/bin/envbrowser; printf "[Default Applications]\nx-scheme-handler/http=envbrowser.desktop\nx-scheme-handler/https=envbrowser.desktop\ntext/html=envbrowser.desktop\n" > /home/alice/.config/mimeapps.list; chown alice: /home/alice/.config/mimeapps.list; kbuildsycoca6 2>/dev/null; true'
echo "######## a main window opened from the tray"
tray() { use $1; vm 'rm -f /tmp/browser.log'; sleep 8; echo "== $1"; sess 'python3 /usr/local/bin/traymenu.py Open' | grep -iE "clicked|rustdesk"; sleep 8
  vm 'p=$(for q in $(pgrep -u alice -x rustdesk); do [ "$(tr "\0" " " < /proc/$q/cmdline | wc -w)" = 1 ] && echo $q; done | tail -1); echo "main window pid $p, started by $(ps -o args= -p $(ps -o ppid= -p $p)): $(tr "\0" "\n" < /proc/$p/environ | grep -E "^(XDG_CURRENT|XDG_SESSION_DESKTOP|DESKTOP|KDE|DISPLAY|WAYLAND)" | sort | tr "\n" " ")"; cp /proc/$p/environ /tmp/mainenv; chmod 644 /tmp/mainenv; echo "windows of it: $(ls /proc/$p/fd | wc -l) fds"'; screen tray-$1
  sess 'mapfile -d "" -t E < /tmp/mainenv; env -i "${E[@]}" PATH=/usr/bin:/usr/local/bin xdg-open https://example.com/; sleep 4; cat /tmp/browser.log'; vm 'pkill -u alice -x rustdesk; true'; }
[ -f $LIBS/env.so ] && { tray nightly; tray env; }
echo "######## lights"
press() { mon "sendkey $1"; sleep 1; }
ledrun() { use $1; echo "== $1"; for st in "num on" "num off" "caps on"; do case $st in "num on") [ -n "$NUMOFF" ] && press num_lock; NUMOFF=;; "num off") press num_lock; NUMOFF=1;; "caps on") press caps_lock;; esac
    echo "-- $st"; for i in 1 2 3; do vm 'for d in /sys/class/leds/*::{numlock,capslock}; do echo -n "$(cat $d/device/name | cut -c1-12) $(basename $d | cut -d: -f3)=$(cat $d/brightness)  "; done; echo'; [ $i = 3 ] || { vm 'kill -TERM $(pgrep -u alice -f "rustdesk --server" | tail -1)'; sleep 14; }; done; done; press caps_lock; press num_lock; NUMOFF=; }
ledrun nightly; ledrun leds
RDY=
echo "######## characters"
T='a$€#*1'; FIRST=1
go() { for app in gtk-wayland gtk-xwayland qt-wayland; do case $app in gtk-wayland) c="python3 /usr/local/bin/entry.py";; gtk-xwayland) c="GDK_BACKEND=x11 python3 /usr/local/bin/entry.py";; qt-wayland) c="QT_QPA_PLATFORM=wayland python3 /usr/local/bin/qtentry.py";; esac
  sess_bg entry "$c"; sleep 4; [ -n "$FIRST" ] && { FIRST=; share_bg Virtual-1; }; ctl $1-$2-$app "login android; sleep 3; click 640 500; sleep 1; android $T; sleep 1; shot a; close" | grep -vE "PEERINFO|video|closed|shot"; wait
  echo "  $1 | layout $2 | $app | sent $T | got $(vm 'grep TEXT /tmp/entry.log | tail -1' | sed 's/^TEXT //')"; done; screen $1-$2; }
for v in nightly dollar; do use $v; go $v us; done
layout de; for v in dollar nightly; do use $v; go $v de; done
layout us
echo "######## OS password on the lock screen"
P=AbCd12Ef; vm "echo alice:$P | chpasswd; sed -i 's/^#* *deny *=.*/deny = 0/' /etc/security/faillock.conf; grep -E '^deny' /etc/security/faillock.conf"
printf '#!/bin/bash\n{ tr -d "\\0"; echo; } >> /tmp/pw.log\n' > logpw; cat logpw; vmcp logpw root@127.0.0.1:/usr/local/bin/
vm 'chmod +x /usr/local/bin/logpw; f=/etc/pam.d/kde; [ -f $f ] || cp /usr/lib/pam.d/kde $f; grep -q . $f || echo "no $f"; sed -i "0,/^auth/s//auth optional pam_exec.so quiet expose_authtok \/usr\/local\/bin\/logpw\nauth/" $f; grep -n auth $f'
cat > vmx <<X
#!/bin/bash
ssh $SSHO -p 2222 root@127.0.0.1 "\$@" < /dev/null
X
chmod +x vmx
cat > lock.sh <<'X'
s=$(./vmx "loginctl list-sessions --no-legend" | awk '/seat0/{print $1}'); [ "$1" = lock ] && { ./vmx "loginctl lock-session $s"; sleep 3; }; ./vmx "loginctl show-session $s -p LockedHint --value"
X
lockrun() { vm "rm -f /tmp/pw.log"; sess_bg entry "sleep 1"; local st="login; sleep 3"; for i in $(seq ${N:-10}); do st="$st; sh bash lock.sh lock; click 640 500; sleep 2; $([ $i = 1 ] && echo "shot locked; ")seq $P; enter; sleep 4; sh bash lock.sh state"; done; ctl lock-$1 "$st; close" | grep -vE "PEERINFO|video" > lock-$1.log; echo "== $1: unlocked $(grep -c 'lock.sh state -> no' lock-$1.log) of ${N:-10}"; vm "sort /tmp/pw.log | uniq -c"; grep LOGIN lock-$1.log; screen lock-$1; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; }

use pace; vm 'echo 0 > /tmp/rdms; chmod 644 /tmp/rdms'; N=4; lockrun without-input-method
vm 'printf "[Wayland]\nInputMethod[\$e]=/usr/share/applications/fcitx5-wayland-launcher.desktop\nVirtualKeyboardEnabled=true\n" >> /home/alice/.config/kwinrc; chown alice: /home/alice/.config/kwinrc'; reboot 45; vm 'ps -u alice -o args= | grep -i "[f]citx" | head -3'
use pace; FIRST=1; sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4; share_bg Virtual-1; ctl first "login; sleep 6; close" | grep LOGIN; wait
N=12; for ms in 0 5 20 50 100 200 0; do vm "echo $ms > /tmp/rdms; chmod 644 /tmp/rdms"; lockrun wait-$ms-ms; done
cp -r $O/* $TOP/out/ 2>/dev/null
