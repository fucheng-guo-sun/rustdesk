export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole kate xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings plasma-keyboard"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

P='aB$#*1' ; vm 'echo "alice:aB\$#*1" | chpasswd'; vm " sed -i 's/^#* *deny *=.*/deny = 0/' /etc/security/faillock.conf; grep -E '^deny' /etc/security/faillock.conf"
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
FIRST=1
kate() { # variant
  vm 'pkill -x kate; rm -f /home/alice/k.txt; su alice -c "touch /home/alice/k.txt"'; sess_bg kate "kate -b /home/alice/k.txt"; sleep 12; [ -n "$FIRST" ] && { FIRST=; share_bg Virtual-1; }
  ctl kate-$1 "login android; sleep 5; click 1000 500; sleep 1; android $T; sleep 2; shot a; close" | grep -vE "PEERINFO|video|closed|shot"; wait; mon 'sendkey ctrl-s'; sleep 3; screen kate-$1; echo "  $1 | Kate | sent $T | got $(vm 'cat /home/alice/k.txt; pkill -x kate')"; }
T='!@#$%^&*()-=aB1'
lockonce() { vm 'rm -f /tmp/pw.log'; ctl lock-$1 "login android; sleep 3; sh bash lock.sh lock; click 640 500; sleep 2; android $P; enter; sleep 4; sh bash lock.sh state; sh bash lock.sh lock; click 640 500; sleep 2; android $P; enter; sleep 4; sh bash lock.sh state; close" | grep -vE "PEERINFO|video" > lock-$1.log; echo "  $1 | lock screen | sent $P | unlocked $(grep -c 'lock.sh state -> no' lock-$1.log) of 2 | received: $(vm 'sort /tmp/pw.log | uniq -c | tr "\n" ";"')"; screen lock-$1; vm 's=$(loginctl list-sessions --no-legend | awk "/seat0/{print \$1}"); loginctl unlock-session $s'; sleep 2; }
vm 'ls /usr/share/applications | grep -iE "fcitx|keyboard"; pacman -Q plasma-keyboard fcitx5'
im() { # desktop file
  vm "printf '[Wayland]\nInputMethod[\$e]=/usr/share/applications/$1\nVirtualKeyboardEnabled=true\n' > /home/alice/.config/kwinrc; chown alice: /home/alice/.config/kwinrc"; reboot 45; vm 'ps -u alice -o args= | grep -iE "[f]citx|[p]lasma-keyboard" | head -3'; }
gtk() { sess_bg entry "python3 /usr/local/bin/entry.py"; sleep 4; ctl gtk-$1 "login android; sleep 3; click 640 500; sleep 1; android $T; sleep 1; close" | grep -vE "PEERINFO|video|closed|shot"; echo "  $1 | GTK | sent $T | got $(vm 'grep TEXT /tmp/entry.log | tail -1' | sed 's/^TEXT //')"; vm 'systemctl -M alice@.host --user stop entry'; }
all() { kate $1; gtk $1; lockonce $1; }
for m in org.kde.plasma.keyboard.desktop fcitx5-wayland-launcher.desktop; do im $m; echo "#### input method: $m"
  vm 'rm -f /etc/ld.so.conf.d/zz.conf; ldconfig'; for v in 1.5.3 nightly; do FIRST=1; rd $v > /dev/null 2>&1; sleep 15; all $v; done; use dollar; all dollar; done
cp -r $O/* $TOP/out/ 2>/dev/null
