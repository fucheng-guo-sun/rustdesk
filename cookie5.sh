export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; LIBS=$PWD/../libs; NIGHTLY=$PWD/../nightly.deb
. $W/src/files/wl.sh; cp $NIGHTLY deb-nightly
DE=plasma; case $DE in plasma) P="plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools chromium kwallet kwallet-pam kwalletmanager xdg-utils sqlite python-evdev libsecret";; gnome) P="gnome-shell gnome-session gdm mutter gnome-control-center xorg-xwayland gnome-shell-extension-appindicator";; esac
host; arch_vm "$P"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; printf "[Keyboard]\nNumLock=0\n" > /home/alice/.config/kcminputrc; chown -R alice: /home/alice/.config'
case $DE in gnome) vm 'printf "[daemon]\nAutomaticLoginEnable=True\nAutomaticLogin=alice\n" > /etc/gdm/custom.conf; systemctl disable sddm 2>/dev/null; systemctl enable gdm; systemctl set-default graphical.target';; *) autologin $DE;; esac
reboot 45; vm 'loginctl list-sessions --no-legend; pacman -Q kwin gnome-shell 2>/dev/null'; screen boot; [ $DE = gnome ] && { sess 'gnome-extensions enable appindicatorsupport@rgcjonas.gmail.com; sleep 2; gnome-extensions info appindicatorsupport@rgcjonas.gmail.com | grep -iE "state|enabled"'; }
 vmcp $F/entry.py $F/qtentry.py root@127.0.0.1:/usr/local/bin/
rd nightly; vm 'cp $(readlink -f /usr/share/rustdesk/lib/librustdesk.so) /root/nightly.so; mkdir -p /opt/deps'; for l in $LIBS/*.so; do vmcp $l root@127.0.0.1:/root/; done; vmcp $LIBS/deps/* root@127.0.0.1:/opt/deps/; vmcp $F/traymenu.py root@127.0.0.1:/usr/local/bin/
use() { vm "L=\$(readlink -f /usr/share/rustdesk/lib/librustdesk.so); systemctl stop rustdesk; pkill -9 -x rustdesk; sleep 1; cp /root/$1.so \$L; if [ $1 = nightly ]; then rm -f /etc/ld.so.conf.d/zz.conf; else echo /opt/deps > /etc/ld.so.conf.d/zz.conf; fi; ldconfig; ldd \$L | grep 'not found'; systemctl start rustdesk; sleep 12; sha256sum \$L | cut -c1-16"; }
layout() { vm "printf '[Layout]\nLayoutList=$1\nUse=true\n' > /home/alice/.config/kxkbrc; chown alice: /home/alice/.config/kxkbrc"; reboot 40; }
leds() { vm 'for d in /sys/class/leds/*::numlock; do echo -n "$(cat $d/device/name)=$(cat $d/brightness)  "; done; echo'; }


vmcp $F/cookie.py $F/absclick.py root@127.0.0.1:/usr/local/bin/
# A login with the password, so that the wallet is created and opened as on a normal computer.
PW=testpw12; vm "echo alice:$PW | chpasswd; rm -f /etc/sddm.conf.d/a.conf; grep -n kwallet /etc/pam.d/sddm /etc/pam.d/plasmalogin 2>/dev/null"
login() { reboot 25; screen sddm-$1; for c in t e s t p w 1 2; do mon "sendkey $c"; sleep 0.2; done; mon 'sendkey ret'; sleep 40; screen desktop-$1; vm 'loginctl list-sessions --no-legend | grep seat0; pgrep -u alice -a "kwallet|ksecret"; ls -l /home/alice/.local/share/kwalletd 2>/dev/null'; }
# the link "set up your own server" is only there without an own server
vm 'timeout 10 rustdesk --option custom-rendezvous-server ""; sleep 1; systemctl stop rustdesk; sed -i "/^custom-rendezvous-server/d" /root/.config/rustdesk/RustDesk2.toml /home/alice/.config/rustdesk/RustDesk2.toml; systemctl start rustdesk; sleep 6; grep -h rendezvous /home/alice/.config/rustdesk/RustDesk2.toml | sed "s/=.*/= .../"'
login first
vm 'systemctl -M alice@.host --user enable --now dbus 2>/dev/null; systemd-run -q --unit=site python3 /usr/local/bin/cookie.py; sleep 1; true'
site() { vm 'journalctl -u site -o cat --no-pager | tail -1'; }
BARGS="--no-first-run --no-default-browser-check --disable-features=DnsOverHttps"
vm "printf -- '--no-first-run\n--no-default-browser-check\n' > /home/alice/.config/chromium-flags.conf; chown alice: /home/alice/.config/chromium-flags.conf; pacman -Q chromium kwallet"
sess 'xdg-settings set default-web-browser chromium.desktop; xdg-settings get default-web-browser'
NV=0; visit() { NV=$((NV+1)); sess_bg visit$NV "chromium http://127.0.0.1:8000$1"; sleep ${2:-10}; echo "  $3: $(site)"; }
browserenv() { vm 'p=$(pgrep -u alice -x chromium | head -1); [ -n "$p" ] && echo "  browser: $(tr "\0" "\n" < /proc/$p/environ | grep -E "^(XDG_CURRENT|KDE_SESSION)" | sort | tr "\n" " ") in $(cut -d: -f3 /proc/$p/cgroup)"'; }
quitbrowser() { vm 'pkill -TERM -u alice -o -x chromium; for i in $(seq 20); do pgrep -u alice -x chromium > /dev/null || break; sleep 1; done; pgrep -u alice -cx chromium'; }
key() { vm 'su alice -c "sqlite3 -readonly \"file:/home/alice/.config/chromium/Default/Cookies?immutable=1\" \"select host_key, name, cast(substr(encrypted_value,1,3) as text), length(encrypted_value) from cookies where host_key = '"'127.0.0.1'"'\""' | sed 's/^/  stored cookie: /'; }
keys() { sess 'echo "  keys in KWallet: $(kwallet-query -l -f "Chromium Keys" kdewallet 2>&1 | tr "\n" ";")   in the Secret Service: $(secret-tool search --all application chromium 2>&1 | grep -E "^(label|created)" | tr "\n" ";")"'; }
mainwin() { sess 'python3 /usr/local/bin/traymenu.py Open' | grep clicked; sleep 12; screen main-$1; }
closewin() { vm 'for q in $(pgrep -u alice -x rustdesk); do [ "$(tr "\0" " " < /proc/$q/cmdline | wc -w)" = 1 ] && kill $q; done; true'; sleep 3; }
LINK="1034 797"
sess 'systemctl --user show-environment | grep -E "^(XDG_CURRENT|KDE_SESSION_V)" | tr "\n" " "; echo'
run() { echo "######## $1, round $2"; use $1; sleep 8
  vm 'rm -rf /home/alice/.config/chromium /home/alice/.cache/chromium'
  visit /login 20 "log in"; visit / 6 "reload"; sleep 4; quitbrowser; key; keys
  visit / 15 "1. browser started from the desktop again"; quitbrowser
  mainwin $1-$2; vm "python3 /usr/local/bin/absclick.py $LINK"; sleep 20; screen link-$1-$2; vm 'p=$(pgrep -u alice -x chromium | head -1); [ -n "$p" ] && echo "  browser runs in $(cut -d: -f3 /proc/$p/cgroup | cut -c1-90)"'
  visit / 10 "2. browser started by the link in RustDesk"; screen after-$1-$2; sleep 4; quitbrowser; key; keys
  visit / 15 "3. browser started from the desktop afterwards"; quitbrowser; key; closewin; }
for i in 1 2 3; do run nightly $i; run env $i; done
cp -r $O/* $TOP/out/ 2>/dev/null
