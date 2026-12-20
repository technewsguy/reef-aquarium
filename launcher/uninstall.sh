#!/bin/sh
# Remove the reef screensaver (the settings in ~/.config/reef stay).
systemctl --user disable --now reef-idle.service 2>/dev/null
rm -f ~/.config/systemd/user/reef-idle.service ~/.local/bin/reef ~/.local/bin/reef-idle ~/.local/bin/reef-config
rm -f ~/.local/share/applications/reef.desktop ~/.local/share/applications/reef-editor.desktop ~/.local/share/applications/reef-editor-vr.desktop
kpackagetool6 --type Plasma/Applet --remove reef.aquarium.screensaver >/dev/null 2>&1
systemctl --user daemon-reload
