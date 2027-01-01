# the controlling computer has a scaled Wayland screen: does a click land where it is made? ctlscale.sh <plasma|gnome|hyprland>
DE=$1; TOP=$(cd ..; pwd); export W=$PWD/work; mkdir -p $W/src/lib $W/pkg $W/out; cp -R files $W/src/files; cp files/* $W/src/lib/; cp ../nightly.deb $W/pkg/; sed -i 's/sha256sum -c || return 1/sha256sum -c || true/' $W/src/files/wl.sh
( . files/lib.sh; export MKARGS="-p 21128:21118"; mk hst ubuntu:24.04; hr "$APT /pkg/nightly.deb xvfb openbox xdotool x11-xserver-utils dbus-x11 xinput procps libgl1-mesa-dri libegl1 libgles2 python3-gi python3-gi-cairo gir1.2-gtk-3.0 >/tmp/apt.log 2>&1; echo host-apt=\$?"; base hst :87
  h "setsid Xvfb :87 -screen 0 1600x900x24 -fbdir /fb >/tmp/x.log 2>&1 </dev/null & sleep 2; dbus-daemon --session --fork --print-address > /tmp/bus"
  h "setsid openbox >/dev/null 2>&1 </dev/null & sleep 1; setsid python3 -u /w/lib/pat2.py 1 0 0 > /tmp/pat.log 2>&1 </dev/null & sleep 2; setsid stdbuf -oL xinput test-xi2 --root > /tmp/xi 2>&1 </dev/null & sleep 1; setsid rustdesk --server >/tmp/server.log 2>&1 </dev/null & sleep 7; cat /tmp/pat.log" )
PW=$(cat $W/pw); . $W/src/files/wl.sh; cp ../nightly.deb deb-nightly 2>/dev/null || cp $W/pkg/nightly.deb deb-nightly; host
case $DE in plasma) P="plasma-workspace plasma-desktop kwin konsole kscreen breeze xorg-xwayland";; gnome) P="gnome-shell gnome-session gdm mutter gnome-control-center xorg-xwayland";; hyprland) P="hyprland xorg-xwayland foot";; esac
arch_vm "$P python-evdev"; vmcp $F/{layout,gscale,absclick}.py root@127.0.0.1:/usr/local/bin/
vm 'mkdir -p /home/alice/.config/hypr; printf "[Daemon]\nAutolock=false\nLockOnResume=false\n" > /home/alice/.config/kscreenlockerrc
cat > /home/alice/.config/hypr/hyprland.lua <<X
hl.monitor({ output = "", mode = "1920x1080", position = "0x0", scale = 1 })
hl.on("hyprland.start", function() hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE DISPLAY") end)
X
chown -R alice: /home/alice/.config'
case $DE in gnome) vm 'printf "[daemon]\nAutomaticLoginEnable=True\nAutomaticLogin=alice\n" > /etc/gdm/custom.conf; systemctl disable sddm 2>/dev/null; systemctl enable gdm; systemctl set-default graphical.target';; *) autologin $DE;; esac
reboot 45; screen boot; vm 'loginctl list-sessions --no-legend; pacman -Q kwin gnome-shell hyprland 2>/dev/null'; rd nightly >/dev/null; vm 'systemctl stop rustdesk; systemctl disable rustdesk; pkill -x rustdesk; modprobe uinput'
setscale() { case $DE in plasma) sess "python3 /usr/local/bin/layout.py '1920x1080 0,0 $1 p'";; gnome) sess "python3 /usr/local/bin/gscale.py $1";; hyprland) vm "sed -i 's/scale = [0-9.]*/scale = $1/' /home/alice/.config/hypr/hyprland.lua"; sess 'hyprctl reload'; sleep 2; sess 'hyprctl monitors | grep -E "scale|at 0x0"';; esac; }
R=0; for s in 1 1 2 1; do R=$((R+1)); echo "################ $DE, scale $s"; setscale $s; sleep 3
  vm 'pkill -u alice -x rustdesk; sleep 1'; sess_bg rc "rustdesk --connect 10.0.2.2:21128 --password $PW"; sleep 25; [ $DE = gnome ] && { mon 'sendkey ret'; sleep 3; }; screen $DE-$R-$s
  cal=$(python3 $F/appcal.py $O/screen-$DE-$R-$s.png V1); echo "  picture of the host on the screen (x y w h): $cal"
  [ "${cal%% *}" = none ] && { vm 'tail -5 /tmp/rc.log'; continue; }
  python3 - $cal <<'P' > pts
import sys; x, y, w, h = map(float, sys.argv[1:])
for fx, fy in ((.1, .15), (.5, .5), (.9, .85), (.2, .8), (.8, .2)): print(round(x + fx * w), round(y + fy * h), round(fx * 1600), round(fy * 900))
P
  while read -r px py hx hy; do n=$(docker exec hst grep -c BTN /tmp/pat.log); vm "timeout 20 python3 /usr/local/bin/absclick.py $px $py"; sleep 0.7; echo "  click at $px,$py | should be $hx,$hy | host got $(docker exec hst grep BTN /tmp/pat.log | tail -1 | cut -d' ' -f4,5), presses +$(($(docker exec hst grep -c BTN /tmp/pat.log) - n))"; done < pts
  screen $DE-$R-$s-after; docker cp hst:/fb/Xvfb_screen0 /tmp/hs.xwd >/dev/null && convert xwd:/tmp/hs.xwd $O/host-$DE-$R.png; docker exec hst cat /tmp/pat.log > $O/pat-$DE-$R.txt; docker exec hst cat /tmp/xi > $O/xi-$DE-$R.txt; grep -c BTN $O/pat-$DE-$R.txt; docker exec hst bash -c ': > /tmp/xi'; done; cp -r $O/* $TOP/out/
