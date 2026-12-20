<p align="center"><img src="assets/logo.png" width="160" alt="Reef Aquarium logo"></p>

# Reef Aquarium

A 3D reef aquarium screensaver for the KDE Plasma 6 desktop on Linux. When your desktop has
been idle for a while, a living reef tank fills the screen: a school of green chromis,
clownfish in their anemone, tangs, a royal gramma, firefish over their burrows, a mandarin
dragonet, a cleaner shrimp on its stations, a zebra moray in its cave, garden eels in the sand
and starfish on the glass. Move the mouse or press a key to close it.

## Features

- **Lighting that follows the clock**: day, dusk and dawn blues, and moonlit nights (or pick one).
- **Fish that behave like fish**: schooling, hiding, cleaning stations, burrows, chases.
- **Bubbling water**: the sound of the air stone, three recordings to choose from (or off).
- **System tray widget**: idle time, how many of each animal (up to 10), lighting, two-screen
  span or mirror, and Start / Quit.
- **Easter egg**: pick up a game controller while the tank is showing and waggle a stick...
- **Respects idle blockers**: it won't start while a video or game is keeping the screen on,
  while the screen is locked, or while SteamVR is running.
- Installs into your home folder only, so it survives SteamOS updates.

## Requirements

- Linux x86_64, KDE Plasma 6 in a **Wayland** session (SteamOS Desktop Mode works)
- A GPU with Vulkan (it falls back to OpenGL 3.3). Tested on an AMD RX 9070 XT; a mid-range
  GPU from the last few years should be fine
- Python 3 and systemd (both standard on SteamOS and most distributions)

**Get it from the KDE Store** (download the `.tar.gz` there), or build it yourself (see
[Build from source](#build-from-source)).

## Install

```sh
tar xzf reef-aquarium-*-linux-x86_64.tar.gz
cd reef-aquarium-*-linux-x86_64
./install.sh
```

The tray widget appears after you log out and back in (also after an update) (or add it under right-click on the tray >
Configure System Tray > Entries). Try the screensaver right away with `reef --screensaver`.

## Uninstall

```sh
~/.local/opt/reef-aquarium/uninstall.sh
```

Your settings in `~/.config/reef/` are kept (and Godot's shader cache in
`~/.local/share/godot/app_userdata/Reef/`); delete them by hand if you want them gone.

## Commands

| Command | What it does |
|---|---|
| `reef --screensaver` | the screensaver, now (closes on mouse or key) |
| `reef` | the tank in a window |
| `reef --quit` | close a running tank |
| `systemctl --user disable --now reef-idle` | turn the screensaver off (`enable --now` turns it on) |

Settings live in `~/.config/reef/reef.toml` (the tray widget edits the same file).

## Build from source

You need [Godot 4.8](https://godotengine.org/download) with its export templates, and
[Git LFS](https://git-lfs.com) (the models and textures are stored with it).

```sh
git lfs install
git clone https://github.com/technewsguy/reef-aquarium.git
cd reef-aquarium
packaging/linux/build-package.sh 1.0.1      # builds build/reef-aquarium-1.0.1-linux-x86_64.tar.gz
```

To run straight from the source tree instead, put `godot` on your `PATH` and run
`launcher/install.sh`: it points `reef` at `godot/` rather than at an exported build.

Layout of the repository: `godot/` is the Godot project (the tank, fish behaviour, shaders,
models), `launcher/` the idle watcher, settings tool and Plasma tray widget, and
`packaging/linux/` the release package scripts.

## Credits

Made by technewsguy with Claude. Fish and invertebrate models were generated with TRELLIS.2 (MIT)
from photos and reference images, then rigged and animated in Blender. Corals, rock, gravel and
sounds are procedural or our own; the sand texture is Poly Haven's `shell_floor_01` (CC0).
Built with the [Godot Engine](https://godotengine.org) (MIT, see `THIRDPARTY.md`).

## License

MIT (see `LICENSE`).
