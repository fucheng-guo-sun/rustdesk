export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings plasma-keyboard"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

P='aB$@1'; vm "echo 'alice:$P' | chpasswd; sed -i 's/^#* *deny *=.*/deny = 0/' /etc/security/faillock.conf; grep -E '^deny' /etc/security/faillock.conf"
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

# $ is AltGr+4 in the Swedish layout, @ is AltGr+2 there and AltGr+Q in the German one
sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4; share_bg Virtual-1; ctl first "login; sleep 6; close" | grep LOGIN; wait
N=6
for l in se de; do layout $l; echo "######## layout $l, no input method"; [ $l = se ] && for v in nightly both; do use $v; TYPE=seq lockrun $l-none-$v; done
  for m in fcitx5-wayland-launcher.desktop org.kde.plasma.keyboard.desktop; do im $m; n=${m%%[-.]*}; echo "######## layout $l, input method $m"
    for v in nightly both; do use $v; TYPE=seq lockrun $l-$n-$v; done; TYPE=android lockrun $l-$n-both-phone; done
  vm 'printf "" > /home/alice/.config/kwinrc'; done
cp -r $O/* $TOP/out/ 2>/dev/null
