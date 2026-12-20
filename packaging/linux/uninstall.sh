#!/bin/sh
# Remove Reef Aquarium. Your settings (~/.config/reef) are kept; delete them by hand if you like.
systemctl --user disable --now reef-idle.service 2>/dev/null
[ -x ~/.local/bin/reef ] && ~/.local/bin/reef --quit 2>/dev/null
rm -f ~/.config/systemd/user/reef-idle.service ~/.local/bin/reef ~/.local/bin/reef-idle ~/.local/bin/reef-config
rm -f ~/.local/share/applications/reef.desktop ~/.local/share/applications/reef-editor.desktop \
	~/.local/share/applications/reef-editor-vr.desktop ~/.local/share/icons/hicolor/512x512/apps/reef-aquarium.png
rm -rf ~/.local/opt/reef-aquarium
kpackagetool6 --type Plasma/Applet --remove reef.aquarium.screensaver >/dev/null 2>&1
systemctl --user daemon-reload
echo "Reef Aquarium removed."
