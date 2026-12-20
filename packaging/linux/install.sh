#!/bin/sh
# Reef Aquarium installer. Everything goes into your home folder (nothing needs root):
#   ~/.local/opt/reef-aquarium/reef.x86_64   the aquarium
#   ~/.local/bin/reef, reef-idle, reef-config the launcher commands
#   ~/.config/reef/reef.toml                 settings (an existing file is kept)
#   ~/.config/systemd/user/reef-idle.service starts the tank when the desktop is idle
#   the "Reef Aquarium" system tray widget, a menu entry and icon
# Run it again to update. --no-enable installs without starting the idle launcher.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
APP=$HOME/.local/opt/reef-aquarium
missing=""
for c in python3 systemctl; do command -v $c >/dev/null 2>&1 || missing="$missing $c"; done
[ -z "$missing" ] || { echo "Reef Aquarium needs:$missing" >&2; exit 1; }
[ "${XDG_SESSION_TYPE:-wayland}" = wayland ] || echo "Note: the idle launcher needs a Wayland session (KDE Plasma 6); the tank itself also runs on X11." >&2

systemctl --user stop reef-idle.service 2>/dev/null || true
[ -x ~/.local/bin/reef ] && ~/.local/bin/reef --quit 2>/dev/null || true
mkdir -p "$APP" ~/.local/bin ~/.config/reef ~/.config/systemd/user ~/.local/share/applications \
	~/.local/share/icons/hicolor/512x512/apps
install -m 755 "$HERE/reef.x86_64" "$APP/reef.x86_64.new" && mv -f "$APP/reef.x86_64.new" "$APP/reef.x86_64"
install -m 755 "$HERE/uninstall.sh" "$APP/uninstall.sh"
sed -e "s|@REEF_BIN@|$APP/reef.x86_64|" "$HERE/launcher/reef" > ~/.local/bin/reef
chmod 755 ~/.local/bin/reef
install -m 755 "$HERE/launcher/reef-idle" ~/.local/bin/reef-idle
install -m 755 "$HERE/launcher/reef-config" ~/.local/bin/reef-config
[ -e ~/.config/reef/reef.toml ] || cp "$HERE/launcher/reef.toml" ~/.config/reef/reef.toml
cp "$HERE/launcher/reef-idle.service" ~/.config/systemd/user/reef-idle.service
cp "$HERE/reef-aquarium.png" ~/.local/share/icons/hicolor/512x512/apps/reef-aquarium.png
for d in reef; do
	sed -e "s|@BIN@|$HOME/.local/bin|" -e "s|^Icon=.*|Icon=reef-aquarium|" "$HERE/launcher/$d.desktop" \
		> ~/.local/share/applications/$d.desktop
done
command -v update-desktop-database >/dev/null && update-desktop-database ~/.local/share/applications 2>/dev/null || true

if command -v kpackagetool6 >/dev/null 2>&1; then
	if kpackagetool6 --type Plasma/Applet --show reef.aquarium.screensaver >/dev/null 2>&1; then
		kpackagetool6 --type Plasma/Applet --upgrade "$HERE/launcher/widget" >/dev/null
	else
		kpackagetool6 --type Plasma/Applet --install "$HERE/launcher/widget" >/dev/null
	fi
	echo "Tray widget installed: it appears in the system tray after you log out and back in"
	echo "(or right-click the tray > Configure System Tray > Entries > Reef Aquarium)."
else
	echo "kpackagetool6 not found: skipped the tray widget (settings are in ~/.config/reef/reef.toml)." >&2
fi

systemctl --user daemon-reload
if [ "${1:-}" != "--no-enable" ]; then
	systemctl --user enable --now reef-idle.service
	echo "Installed. The aquarium starts after $(grep -m1 '^timeout' ~/.config/reef/reef.toml | tr -dc 0-9) s idle;"
	echo "move the mouse or press a key to close it. Try it now: reef --screensaver"
else
	echo "Installed (idle launcher not started: systemctl --user enable --now reef-idle)."
fi
