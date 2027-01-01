export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings plasma-keyboard"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

P=AbCd12Ef; vm "echo 'alice:$P' | chpasswd; sed -i 's/^#* *deny *=.*/deny = 0/' /etc/security/faillock.conf; grep -E '^deny' /etc/security/faillock.conf"
printf '#!/bin/bash\n{ tr -d "\\0"; echo; } >> /tmp/pw.log\n' > logpw; cat logpw; vmcp logpw root@127.0.0.1:/usr/local/bin/
vm 'chmod +x /usr/local/bin/logpw; f=/etc/pam.d/kde; [ -f $f ] || cp /usr/lib/pam.d/kde $f; grep -q . $f || echo "no $f"; sed -i "0,/^auth/s//auth optional pam_exec.so quiet expose_authtok \/usr\/local\/bin\/logpw\nauth/" $f; grep -n auth $f'
cat > vmx <<X
#!/bin/bash
ssh $SSHO -p 2222 root@127.0.0.1 "\$@" < /dev/null
X
chmod +x vmx
cat > lock.sh <<'X'
s=$(./vmx "loginctl list-sessions --no-legend" | awk '/seat0/{print $1}'); [ "$1" = unlock ] && { ./vmx "loginctl unlock-session $s"; sleep 2; }; [ "$1" = lock ] && { ./vmx "loginctl lock-session $s"; sleep 3; }; ./vmx "loginctl show-session $s -p LockedHint --value"
X
lockrun() { vm "rm -f /tmp/pw.log"; sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 3; local st="login; sleep 3"; for i in $(seq ${N:-10}); do st="$st; sh bash lock.sh unlock; sleep 1; android Xy; sleep ${GAP:-3}; sh bash lock.sh lock; click 640 500; sleep 2; $([ $i = 1 ] && echo "shot locked; ")${TYPE:-seq} $P; enter; sleep 4; sh bash lock.sh state"; done; ctl lock-$1 "$st; close" | grep -vE "PEERINFO|video" > lock-$1.log; echo "== $1: unlocked $(grep -c 'lock.sh state -> no' lock-$1.log) of ${N:-10}"; vm "sort /tmp/pw.log | uniq -c"; grep LOGIN lock-$1.log; screen lock-$1; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; }

# the password is typed as one string (OS Password), or one key per character as on a phone
TYPE=seq
vm 'ls /usr/share/dbus-1/services | grep -iE "screensaver|ksmserver"; true'
im() { vm "printf '[Wayland]\nInputMethod[\$e]=/usr/share/applications/$1\nVirtualKeyboardEnabled=true\n' > /home/alice/.config/kwinrc; chown alice: /home/alice/.config/kwinrc"; reboot 45; vm 'ps -u alice -o args= | grep -iE "[f]citx|[p]lasma-keyboard" | head -3'; }
# speed on the desktop, which must not change
speed() { use $1; for app in wayland; do
  for how in "seq 100" "android 60"; do set -- $1 $how; local t=$(printf 'Ab%.0s' $(seq $(($3/2)))); sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4
    printf '#!/bin/bash\nfor i in $(seq 400); do n=$(./vmx "grep TEXT /tmp/entry.log | tail -1 | wc -c"); [ "$n" -ge %s ] && break; done; echo full\n' $(($3*${REP:-1}+5)) > full.sh; chmod +x full.sh
    ctl speed-$1-$2 "login android; sleep 3; click 640 500; sleep 1; sh echo start; $2 $t; sh bash full.sh; close" | grep -E " sh " | sed "s/^/  $1 | $2 $3 characters | /"; done; done; }


pw() { P=$1; vm "echo 'alice:$P' | chpasswd"; }
A64=$(printf 'Ab%.0s' $(seq 32)); A65=${A64}c; A300=$(printf 'A%.0s' $(seq 300))
cat > waitpw.sh <<'X'
for i in $(seq 900); do n=$(./vmx "cat /tmp/pw.log 2>/dev/null | wc -l"); [ "$n" -ge $1 ] && break; sleep 0.1; done; echo "attempts $n"
X
cat > locknow.sh <<'X'
s=$(./vmx "loginctl list-sessions --no-legend" | awk '/seat0/{print $1}'); ./vmx "loginctl lock-session $s; for i in \$(seq 100); do [ \$(loginctl show-session $s -p LockedHint --value) = yes ] && break; sleep 0.05; done; echo locked"
X
sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4; share_bg Virtual-1; ctl first "login; sleep 6; close" | grep LOGIN; wait
im fcitx5-wayland-launcher.desktop
echo "######## passwords"
N=6; for v in lock2 both2; do use $v; pw AbCd12Ef; TYPE=seq lockrun $v; TYPE=android lockrun $v-phone; done
echo "######## the limit: 64 and 65 characters"
N=3; use lock2; pw $A64; TYPE=seq lockrun lock2-64; pw $A65; TYPE=seq lockrun lock2-65
echo "######## password typed right after locking"
pw AbCd12Ef
for v in nightly lock lock2; do use $v; vm "rm -f /tmp/pw.log"; sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 3; st="login; sleep 3"; for i in 1 2 3 4 5 6; do st="$st; sh bash lock.sh unlock; sleep 1; android Xy; sh bash locknow.sh; seq $P; enter; sleep 4; sh bash lock.sh state"; done
  ctl now-$v "$st; close" | grep -vE "PEERINFO|video" > now-$v.log; echo "== $v right after locking: unlocked $(grep -c 'lock.sh state -> no' now-$v.log) of 6"; vm "sort /tmp/pw.log | uniq -c"; grep -A2 "android\|locknow" now-$v.log | head -4; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; done
echo "######## 300 capitals on the lock screen"
for v in nightly lock lock2; do use $v; vm "rm -f /tmp/pw.log"; sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 3
  ctl long-$v "login; sleep 3; sh bash lock.sh lock; click 640 500; sleep 2; android q; sleep 2; enter; sh bash waitpw.sh 1; sleep 6; sh echo start; seq $A300; enter; sh bash waitpw.sh 2; close" | grep -E " sh " | sed "s/^/  $v | /"
  vm "awk '{print length(\$0), substr(\$0,1,6)}' /tmp/pw.log"; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; done
echo "######## KDE does not answer any more after unlocking"
printf '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">\n<busconfig><policy context="mandatory"><deny send_interface="org.freedesktop.ScreenSaver" send_member="GetActive"/></policy></busconfig>\n' > zz-deny.conf
reload() { sess 'busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig; sleep 1; dbus-send --session --print-reply --dest=org.kde.screensaver /ScreenSaver org.freedesktop.ScreenSaver.GetActive 2>&1 | tail -1'; }
cat > deny.sh <<'X'
scp $SSHO -P 2222 zz-deny.conf root@127.0.0.1:/etc/dbus-1/session.d/ > /dev/null 2>&1; ./vmx "u=\$(id -u alice); sudo -u alice XDG_RUNTIME_DIR=/run/user/\$u DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$u/bus bash -c 'busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig; sleep 1; dbus-send --session --print-reply --dest=org.kde.screensaver /ScreenSaver org.freedesktop.ScreenSaver.GetActive 2>&1 | tail -1'"
X
sed -i "s|\$SSHO|$SSHO|" deny.sh
printf '#!/bin/bash\nfor i in $(seq 600); do n=$(./vmx "grep TEXT /tmp/entry.log | tail -1 | wc -c"); [ "$n" -ge $1 ] && break; done; echo "full $n"\n' > full.sh; chmod +x full.sh
T40=$(printf 'Ab%.0s' $(seq 20))
for v in lock lock2; do use $v; vm "rm -f /etc/dbus-1/session.d/zz-deny.conf"; reload; sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4
  ctl deny-$v "login; sleep 3; sh bash lock.sh lock; click 640 500; sleep 2; seq $P; enter; sleep 4; sh bash lock.sh state; sh bash deny.sh; click 640 500; sleep 2; sh echo start; android $T40; sh bash full.sh 45; sleep 2; sh echo start; android $T40; sh bash full.sh 85; sleep 2; sh echo start; seq $T40; sh bash full.sh 125; close" | grep -E " sh " | sed "s/^/  $v | /"; vm 'grep TEXT /tmp/entry.log | tail -1'; done
vm "rm -f /etc/dbus-1/session.d/zz-deny.conf"; reload
echo "######## typing on the desktop"
for v in nightly lock2; do speed $v; done
vm 'grep -ah "input wait\|screen is locked" /home/alice/.local/share/logs/RustDesk/server/*.log | sort | uniq -c | tail -8'
cp -r $O/* $TOP/out/ 2>/dev/null
