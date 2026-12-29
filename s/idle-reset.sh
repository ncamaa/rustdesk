V=nightly
. files/lib.sh; host
pkgs xorg xserver-xorg-video-dummy xfce4 lightdm light-locker xfce4-terminal x11-apps x11-xserver-utils
vmsh <<'X'
cat > /etc/X11/xorg.conf <<'C'
Section "Device"
    Identifier  "DummyDevice"
    Driver      "dummy"
    VideoRam    256000
EndSection
Section "Monitor"
    Identifier  "DummyMonitor"
    HorizSync   30-70
    VertRefresh 50-75
EndSection
Section "Screen"
    Identifier  "DummyScreen"
    Device      "DummyDevice"
    Monitor     "DummyMonitor"
    SubSection "Display"
        Depth   24
        Modes   "1920x1080"
    EndSubSection
EndSection
C
curl -fsSLo /root/old.deb https://github.com/rustdesk/rustdesk/releases/download/1.5.0/rustdesk-1.5.0-x86_64.deb; DEBIAN_FRONTEND=noninteractive apt-get install -yq /root/old.deb >/tmp/old.log 2>&1; echo old=$?
X


st() { state | grep -E "Class=(user|greeter)" | grep -v "Name=root" | awk '{print $2,$4,$6,$7,$8}' | tr '\n' ';'; echo; }
rustdesk; reboot 30; options; vm 'rustdesk --version; dpkg -l light-locker xfce4 | awk "/^ii/{print \$2,\$3}"; cat /etc/xdg/autostart/light-locker.desktop | grep Exec'
reboot 1; ctl boot 60 "alice|$OSPW"; st
vm 'P=$(pgrep -u alice -x xfce4-session | head -1); tr "\0" "\n" < /proc/$P/environ | grep -E "^(DISPLAY|XAUTHORITY|DBUS_SESSION|XDG_)" > /tmp/env; pgrep -a light-locker'
al() { vm "systemd-run -q --wait --pipe --uid=alice -p EnvironmentFile=/tmp/env $*"; }
al xset q | grep -A1 -i "screen saver"
al sh -c '"gsettings list-recursively apps.light-locker; xfconf-query -c xfce4-power-manager -l -v; xfconf-query -c xfce4-screensaver -l -v"'
lock() { al light-locker-command -l; sleep $1; echo -n "locked: "; st; }
local_unlock() { for c in $(echo "$OSPW" | grep -o .) ret; do mon "sendkey $c"; sleep 0.15; done; }
watch_() { for t in 3 6 6 10 15; do sleep $t; echo -n "  +$t s: "; st; done; }
al xset s 60 60; al xset q | grep -i "timeout"
clean() { for _c in 1 2 3; do st | grep -q "Name=alice Display=:0 Class=user Active=yes" && break; local_unlock; sleep 2; al xset s reset; sleep 12; done; al xset s reset; echo -n "start: "; st; }
fix reset; sleep 8; vm "systemctl is-active rustdesk; ss -ltnp | grep -c 21118"
for n in 1 2 3; do echo "#### reset, protocol client, no input, round $n"; clean; lock 100; ctl N$n 40 "$OSPW"; st; done
echo "#### reset, a connection without any input: does the session still lock?"; clean; (ctl idle 100 & sleep 45; echo -n "+45 s: "; st; sleep 40; echo -n "+85 s: "; st; wait); st
echo "#### reset, a connection to a locked session unlocks nothing"; clean; lock 100; ctl locked 20; st
echo "#### reset, keyboard permission off on the host: as on master"; clean; lock 100; (sleep 7.2; vm 'rustdesk --option enable-keyboard N'; ) & ctl noperm 40 "$OSPW"; st; vm 'rustdesk --option enable-keyboard ""'
echo "#### reset, the controller reconnects as view-only: as on master"; clean; lock 100; VIEWONLY=1 ctl view 40 "$OSPW"; st
echo "#### reset, transfer of the log"; vm 'grep -rhE "wakelock|screen saver" /home/alice/.local/share/logs /var/lib/lightdm 2>/dev/null | tail -8'
