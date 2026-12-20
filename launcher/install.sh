#!/bin/sh
# Install the reef screensaver for this user: `reef` and `reef-idle` in ~/.local/bin, the settings
# in ~/.config/reef/reef.toml (an existing one is kept), the idle launcher as a user service, and
# the "Reef Aquarium" tray widget with all the settings (it shows in the system tray after
# plasmashell restarts, or add it in the tray's settings under Entries).
# --no-enable installs without starting the launcher.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
REEF_DIR=$(cd "$HERE/../godot" && pwd)
GODOT=$(command -v godot || true)
[ -n "$GODOT" ] || { echo "godot not found on PATH" >&2; exit 1; }
GODOT=$(readlink -f "$GODOT")
mkdir -p ~/.local/bin ~/.config/reef ~/.config/systemd/user
sed -e "s|@REEF_DIR@|$REEF_DIR|" -e "s|@GODOT@|$GODOT|" "$HERE/reef" > ~/.local/bin/reef
install -m 755 "$HERE/reef-idle" ~/.local/bin/reef-idle
chmod 755 ~/.local/bin/reef
[ -e ~/.config/reef/reef.toml ] || cp "$HERE/reef.toml" ~/.config/reef/reef.toml
cp "$HERE/reef-idle.service" ~/.config/systemd/user/reef-idle.service
install -m 755 "$HERE/reef-config" ~/.local/bin/reef-config
rm -f ~/.local/share/applications/reef-settings.desktop        # (the old settings window)
# the application menu: start the tank now
mkdir -p ~/.local/share/applications
for d in reef; do
	sed -e "s|@BIN@|$HOME/.local/bin|" "$HERE/$d.desktop" > ~/.local/share/applications/$d.desktop
done
command -v update-desktop-database >/dev/null && update-desktop-database ~/.local/share/applications 2>/dev/null || true
# the tray widget: all the settings in the system tray
if kpackagetool6 --type Plasma/Applet --show reef.aquarium.screensaver >/dev/null 2>&1; then
	kpackagetool6 --type Plasma/Applet --upgrade "$HERE/widget" >/dev/null
else
	kpackagetool6 --type Plasma/Applet --install "$HERE/widget" >/dev/null
fi
systemctl --user daemon-reload
if [ "${1:-}" != "--no-enable" ]; then
	systemctl --user enable --now reef-idle.service
	echo "reef-idle is running: the tank appears after $(grep -m1 '^timeout' ~/.config/reef/reef.toml | tr -dc 0-9) s idle"
fi
