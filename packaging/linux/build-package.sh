#!/bin/sh
# Build the public Linux package: build/reef-aquarium-VERSION-linux-x86_64.tar.gz
# (exported game + launcher + tray widget + install/uninstall + docs). Usage: build-package.sh VERSION
set -eu
VER=${1:?usage: build-package.sh VERSION}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
NAME=reef-aquarium-$VER-linux-x86_64
OUT=$ROOT/build/$NAME
rm -rf "$OUT"; mkdir -p "$OUT/launcher"
(cd "$ROOT/godot" && godot --headless --export-release Linux "$OUT/reef.x86_64")
[ -s "$OUT/reef.x86_64" ] || { echo "export failed" >&2; exit 1; }
P=$ROOT/packaging/linux
cp "$P/install.sh" "$P/uninstall.sh" "$P/README.md" "$P/LICENSE" "$P/THIRDPARTY.md" "$OUT/"
cp "$ROOT/godot/icon.png" "$OUT/reef-aquarium.png"
cp "$P/reef" "$OUT/launcher/reef"
L=$ROOT/launcher
cp "$L/reef-idle" "$L/reef-config" "$L/reef-idle.service" "$L/reef.toml" \
	"$L/reef.desktop" "$OUT/launcher/"
cp -r "$L/widget" "$OUT/launcher/widget"
find "$OUT" -name __pycache__ -prune -exec rm -rf {} +
sed -i "s/\"Version\": \"[^\"]*\"/\"Version\": \"$VER\"/" "$OUT/launcher/widget/metadata.json"
(cd "$ROOT/build" && rm -f "$NAME.tar.gz" && tar czf "$NAME.tar.gz" "$NAME")
ls -la "$ROOT/build/$NAME.tar.gz"
