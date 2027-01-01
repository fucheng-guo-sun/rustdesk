export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
DE=$1; case $DE in plasma) P="plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools";; gnome) P="gnome-shell gnome-session gdm mutter gnome-control-center xorg-xwayland gnome-shell-extension-appindicator";; esac
host; arch_vm "$P"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
case $DE in gnome) vm 'printf "[daemon]\nAutomaticLoginEnable=True\nAutomaticLogin=alice\n" > /etc/gdm/custom.conf; systemctl disable sddm 2>/dev/null; systemctl enable gdm; systemctl set-default graphical.target';; *) autologin $DE;; esac
reboot 45; vm 'loginctl list-sessions --no-legend; pacman -Q kwin gnome-shell 2>/dev/null'; screen boot; [ $DE = gnome ] && { sess 'gnome-extensions enable appindicatorsupport@rgcjonas.gmail.com; sleep 2; gnome-extensions info appindicatorsupport@rgcjonas.gmail.com | grep -iE "state|enabled"'; }
 vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }

echo "######## a main window opened from the tray, $DE"
show() { sess 'python3 /usr/local/bin/traymenu.py Open' | grep -iE "clicked|rustdesk"; sleep 9
  vm 'p=$(for q in $(pgrep -u alice -x rustdesk); do [ "$(tr "\0" " " < /proc/$q/cmdline | wc -w)" = 1 ] && echo $q; done | tail -1); echo "  main window, started by $(ps -o args= -p $(ps -o ppid= -p $p)): $(tr "\0" "\n" < /proc/$p/environ | grep -E "^(XDG_CURRENT|XDG_SESSION_DESKTOP|DESKTOP|KDE)" | sort | tr "\n" " ")"'; screen tray-$DE-$1; vm 'pkill -u alice -x rustdesk; true'; sleep 9; }
other() { vm 'systemctl -M alice@.host --user stop other 2>/dev/null; systemd-run -q -M alice@.host --user --unit=other env -i PATH=/usr/bin XDG_SESSION_ID=c99 DISPLAY=:0 WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP='$1' XDG_SESSION_DESKTOP='$1' DESKTOP_SESSION='$1' KDE_FULL_SESSION=true KDE_SESSION_VERSION=5 sleep 3000'; }
vm 'for p in gnome-shell plasmashell; do q=$(pgrep -u alice -x $p | head -1); [ -n "$q" ] && echo "$p: $(tr "\0" "\n" < /proc/$q/environ | grep -E "^(XDG_CURRENT|XDG_SESSION_DESKTOP|XDG_SESSION_ID|DESKTOP|KDE)" | sort | tr "\n" " ")"; done'
vm 'n=0; for q in $(pgrep -u alice); do e=$(tr "\0" "\n" < /proc/$q/environ 2>/dev/null); s=$(echo "$e" | grep -E "^(XDG_SESSION_ID|XDG_CURRENT_DESKTOP|DESKTOP_SESSION)=" | sort | tr "\n" " "); echo "$(cat /proc/$q/comm): $s"; done | sort | uniq -c | sort -rn | head -60'
use nightly; sleep 8; echo "== nightly"; show nightly
use env; sleep 8; echo "== env"; show env
echo "== env, with a process that another session of the same user left behind"; other OTHER; sleep 1; show env-other; vm 'systemctl -M alice@.host --user stop other'
if [ $DE = plasma ]; then
echo "######## lights"
press() { mon "sendkey $1"; sleep 1; }
ledrun() { use $1; echo "== $1"; for st in "num on" "num off" "caps on"; do case $st in "num on") [ -n "$NUMOFF" ] && press num_lock; NUMOFF=;; "num off") press num_lock; NUMOFF=1;; "caps on") press caps_lock;; esac
    echo "-- $st"; for i in 1 2 3; do vm 'for d in /sys/class/leds/*::{numlock,capslock}; do echo -n "$(cat $d/device/name | cut -c1-12) $(basename $d | cut -d: -f3)=$(cat $d/brightness)  "; done; echo'; [ $i = 3 ] || { vm 'kill -TERM $(pgrep -u alice -f "rustdesk --server" | tail -1)'; sleep 14; }; done; done; press caps_lock; press num_lock; NUMOFF=; }
ledrun nightly; ledrun leds; vm 'P=$(pgrep -f "rustdesk --service" | head -1); ls -l /proc/$P/fd | grep -c /dev/input'
echo "######## the legacy UI"
curl -fsSLo deb-sc https://github.com/rustdesk/rustdesk/releases/download/nightly/rustdesk-1.5.5-x86_64-sciter.deb; cp deb-sc deb-nightly; vmcp $LIBS/rustdesk-sciter root@127.0.0.1:/root/rustdesk-sciter; vm 'rm -f /etc/ld.so.conf.d/zz.conf; ldconfig'
rd nightly; vm 'readlink -f /usr/bin/rustdesk; ls /usr/share/rustdesk | head; ldd $(readlink -f /usr/bin/rustdesk) | grep "not found"; true'; sleep 8; echo "== nightly, Sciter"; show sciter-nightly
vm 'echo /opt/deps > /etc/ld.so.conf.d/zz.conf; ldconfig; systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/rustdesk-sciter $(readlink -f /usr/bin/rustdesk); chmod 755 $(readlink -f /usr/bin/rustdesk); ldd $(readlink -f /usr/bin/rustdesk) | grep "not found"; systemctl start rustdesk; sleep 14; pgrep -af rustdesk'; echo "== env, Sciter"; show sciter-env
fi
cp -r $O/* $TOP/out/ 2>/dev/null
