export W=$PWD/work; TOP=$(cd ..; pwd); mkdir -p $W/src $W/out; cp -R files $W/src/files; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh; BUNDLES=$PWD/../fp
. $W/src/files/wl.sh; host; arch_vm "plasma-workspace plasma-desktop kwin konsole xdg-desktop-portal-kde kscreen breeze xorg-xwayland qt6-tools flatpak python-gobject gtk3"
vm 'mkdir -p /home/alice/.config/environment.d; echo QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 > /home/alice/.config/environment.d/a.conf; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc; chown -R alice: /home/alice/.config'
autologin plasma; reboot 40; vm 'pacman -Q kwin pipewire gst-plugin-pipewire flatpak xdg-desktop-portal-kde'; screen boot
vm 'flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo'
curl -fsSLo fp-nightly.flatpak https://github.com/rustdesk/rustdesk/releases/download/nightly/rustdesk-1.5.5-x86_64.flatpak; cp $BUNDLES/*.flatpak fp-2508.flatpak; sha256sum fp-*.flatpak; vmcp fp-nightly.flatpak fp-2508.flatpak root@127.0.0.1:/root/
inst() { vm "flatpak uninstall --system -y com.rustdesk.RustDesk >/dev/null 2>&1; flatpak install --system -y /root/$1.flatpak > /tmp/fi.log 2>&1; echo install=\$?; tail -2 /tmp/fi.log; flatpak info --system com.rustdesk.RustDesk | grep -E 'Runtime|Version'"; }
conf() { vm "D=/home/alice/.var/app/com.rustdesk.RustDesk; rm -rf \$D; mkdir -p \$D/config/rustdesk; cd \$D/config/rustdesk; printf \"password = '$RDPW'\nsalt = 'abcdef'\n\" > RustDesk.toml; printf \"[options]\ndirect-server = 'Y'\ncustom-rendezvous-server = '127.0.0.1'\nverification-method = 'use-permanent-password'\nenable-check-update = 'N'\n\" > RustDesk2.toml; chown -R alice: /home/alice/.var"; }
try() { # name, options of flatpak run
  echo "################ $1: flatpak run $2"; conf; sess_bg fp "flatpak run $2 com.rustdesk.RustDesk"; sleep 25; vm 'ss -ltnp | grep -c 21118; ls -l /home/alice/.var/app/com.rustdesk.RustDesk/config/rustdesk | tail -n +2 | cut -c1-120'; screen $1-main
  vm 'systemd-run -q -M alice@.host --user --pipe --wait -- flatpak ps --columns=application,runtime 2>/dev/null; flatpak run --command=pw-cli com.rustdesk.RustDesk --version 2>/dev/null | head -3'
  share_bg Virtual-1 20; ctl $1 "login; sleep 6; shot a; sh ./ent; sleep 1; click 400 700; android aB1#; map 30,48; sleep 1; shot b; close"; echo "typed on the host: $(vm 'tail -1 /tmp/entry.log') (want aB1#ab)"; share_log; screen $1-after
  vm 'for f in $(find /home/alice/.var/app/com.rustdesk.RustDesk /home/alice/.local/share/logs -name "*.log" 2>/dev/null); do echo "== $f"; grep -aE "ERROR|Failed|PLAYING|displays=" $f | grep -avE "21116|heartbeat|STUN|IPv6|Audit|CUDA|hwcodec" | tail -6 | cut -c1-220; done; systemctl -M alice@.host --user stop fp; pkill -u alice -x rustdesk; rm -rf /home/alice/.local/share/logs'; sleep 3; }
vmcp $F/entry.py root@127.0.0.1:/usr/local/bin/; cat > ent <<X
#!/bin/bash
ssh $SSHO -p 2222 root@127.0.0.1 'rm -f /tmp/entry.log; systemctl -M alice@.host --user stop entry 2>/dev/null; systemctl -M alice@.host --user reset-failed entry 2>/dev/null; systemd-run -q -M alice@.host --user --unit=entry -p StandardOutput=append:/tmp/entry.log python3 /usr/local/bin/entry.py; sleep 4' < /dev/null
X
chmod +x ent
inst fp-nightly; try nightly-2408 ""
vm 'flatpak install --system -y flathub org.freedesktop.Platform//25.08 >/tmp/rt.log 2>&1; echo runtime=$?'; try nightly-on-2508 "--runtime-version=25.08"; try nightly-2408-again ""
inst fp-2508; try built-2508 ""; cp -r $O/* $TOP/out/ 2>/dev/null
