# Quetoo HUD Studio

Native macOS HUD and crosshair editor for [Quetoo](https://github.com/jdolan/quetoo), written in [Blood](https://github.com/anomalyco/blood).

Exports standard Quetoo `ui/hud/<name>/` (`hud.json` + `hud.css`) packs and `pics/ch*.svg` crosshairs directly into Quetoo's user directory, strictly constrained to what Quetoo and ObjectivelyMVC actually support.

## Build

Needs an Apple silicon Mac with macOS 15+, Xcode Command Line Tools and Blood 0.0.28.

```sh
scripts/build-macos.sh
open "build/Quetoo HUD Studio.app"
```

See [docs/blood-macos-setup.md](docs/blood-macos-setup.md) for installing Blood, signing and notarizing.
