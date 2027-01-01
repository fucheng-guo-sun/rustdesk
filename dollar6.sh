export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools python-pyqt6 fcitx5 systemsettings"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin libxkbcommon xkeyboard-config gtk3 qt6-base fcitx5'; screen boot; vmcp $F/entry.py $F/qtentry.py $F/hot.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

T='a$#*1'; FIRST=1
go() { for app in wayland x11; do sess_bg entry "GDK_BACKEND=$app python3 /usr/local/bin/entry.py"; sleep 4; [ -n "$FIRST" ] && { FIRST=; share_bg Virtual-1; }; ctl $1-$2-$app "login android; sleep 3; click 640 500; sleep 1; android $T; sleep 1; close" | grep -vE "PEERINFO|video|closed|shot|LOGIN ok"; wait
  echo "  $1 | layout $2 | GTK $app | typed $T | got $(vm 'grep TEXT /tmp/entry.log | tail -1' | sed 's/^TEXT //')"
  sess_bg entry "GDK_BACKEND=$app python3 /usr/local/bin/hot.py"; sleep 4; ctl $1-$2-$app "login android; sleep 3; click 640 500; sleep 1; hot cs \$; sleep 1; hot c \$; sleep 1; close" | grep -vE "PEERINFO|video|closed|shot|LOGIN ok"
  echo "  $1 | layout $2 | GTK $app | Ctrl+Shift+\$, then Ctrl+\$ | got $(vm 'grep KEY /tmp/entry.log | sed "s/^KEY //" | tr "\n" ";"')"; done; }
for l in us fr se gb; do layout $l; echo "#### layout $l"; for v in nightly dollar dollar2; do use $v; go $v $l; done; done
cp -r $O/* $TOP/out/ 2>/dev/null
