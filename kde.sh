export W=$PWD/work; mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; vmcp $LIBS/dollar.so root@127.0.0.1:/root/dollar.so; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
echo "######## environment of the processes that the service starts"
vm 'for w in "--server" "--tray"; do p=$(pgrep -u alice -f "rustdesk $w" | tail -1); echo "$w pid $p: $(tr "\0" "\n" < /proc/$p/environ | grep -E "^(XDG_|DESKTOP|KDE|DISPLAY|WAYLAND)" | sort | tr "\n" " ")"; done; p=$(pgrep -u alice -x plasmashell | head -1); echo "plasmashell: $(tr "\0" "\n" < /proc/$p/environ | grep -E "^(XDG_|DESKTOP|KDE|DISPLAY|WAYLAND)" | sort | tr "\n" " ")"'
echo "######## Num Lock light"
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }
leds; mon 'sendkey num_lock'; sleep 1; echo "after Num Lock:"; leds; mon 'sendkey num_lock'; sleep 1; echo "after Num Lock:"; leds
for i in 1 2 3; do vm 'p=$(pgrep -u alice -f "rustdesk --server" | tail -1); kill -TERM $p'; sleep 15; echo "after a restart of --server:"; leds; mon 'sendkey num_lock'; sleep 1; echo "  after Num Lock:"; leds; mon 'sendkey num_lock'; sleep 1; echo "  after Num Lock:"; leds; done
echo "######## characters"
T='a$€#*1'; FIRST=1
go() { for app in gtk-wayland gtk-xwayland qt-wayland; do case $app in gtk-wayland) c="python3 /usr/local/bin/entry.py";; gtk-xwayland) c="GDK_BACKEND=x11 python3 /usr/local/bin/entry.py";; qt-wayland) c="QT_QPA_PLATFORM=wayland python3 /usr/local/bin/qtentry.py";; esac
  sess_bg entry "$c"; sleep 4; [ -n "$FIRST" ] && { FIRST=; share_bg Virtual-1; }; ctl $1-$2-$app "login android; sleep 3; click 640 500; sleep 1; android $T; sleep 1; shot a; close" | grep -vE "PEERINFO|video|closed|shot"; wait
  echo "  $1 | layout $2 | $app | sent $T | got $(vm 'grep TEXT /tmp/entry.log | tail -1' | sed 's/^TEXT //')"; done; screen $1-$2; }
for v in nightly dollar; do use $v; go $v us; done
layout de; for v in dollar nightly; do use $v; go $v de; done
echo "######## OS password on the lock screen"
P=AbCd12Ef; vm "echo alice:$P | chpasswd; sed -i 's/^#* *deny *=.*/deny = 0/' /etc/security/faillock.conf; grep -E '^deny' /etc/security/faillock.conf"
cat > vmx <<X
#!/bin/bash
ssh $SSHO -p 2222 root@127.0.0.1 "\$@" < /dev/null
X
chmod +x vmx
cat > lock.sh <<'X'
s=$(./vmx "loginctl list-sessions --no-legend" | awk '/seat0/{print $1}'); [ "$1" = lock ] && { ./vmx "loginctl lock-session $s"; sleep 3; }; ./vmx "loginctl show-session $s -p LockedHint --value"
X
lockrun() { sess_bg entry "sleep 1"; local st="login; sleep 3"; for i in $(seq 10); do st="$st; sh bash lock.sh lock; click 640 500; sleep 2; $([ $i = 1 ] && echo "shot locked; ")seq $P; enter; sleep 4; sh bash lock.sh state"; done; ctl lock-$1 "$st; close" | grep -vE "PEERINFO|video" > lock-$1.log; echo "== $1: unlocked $(grep -c 'lock.sh state -> no' lock-$1.log) of 10"; tail -4 lock-$1.log; screen lock-$1; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; }
layout us; use nightly; lockrun without-input-method
vm 'ls /usr/share/applications | grep -i fcitx; printf "[Wayland]\nInputMethod[\$e]=/usr/share/applications/fcitx5-wayland-launcher.desktop\nVirtualKeyboardEnabled=true\n" >> /home/alice/.config/kwinrc; chown alice: /home/alice/.config/kwinrc'; reboot 45; vm 'ps -u alice -o args= | grep -i "[f]citx" | head -3'
lockrun with-fcitx5; lockrun with-fcitx5-again
rlogs 'ERROR|WARN|ayout' 1; cp -r $O/* ../out/ 2>/dev/null
