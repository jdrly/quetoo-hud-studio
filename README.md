# Quetoo HUD Studio

Native macOS HUD and crosshair editor for [Quetoo](https://github.com/jdolan/quetoo), written in [Blood](https://github.com/anomalyco/blood).

Exports standard Quetoo `ui/hud/<name>/` (`hud.json` + `hud.css`) packs and `pics/ch*.svg` crosshairs directly into Quetoo's user directory, strictly constrained to what Quetoo and ObjectivelyMVC actually support.

## What it does

- **HUD Studio:** start from Quetoo Default, Quetoo Chrome or Competitive Compact, or open an installed pack. Move, restyle and
  hide every widget with controls that only offer what Quetoo reads. The 16:9 preview uses Quetoo's own layout rules and fonts.
- **Crosshair Studio:** seven parametric shapes with a black outline, previewed in any color over dark, arena, bright and
  bright green enemy backdrops, at actual size too.
- **Install to Quetoo:** checks the files, writes them to Quetoo's user directory, and gives you the console command that loads
  them. It asks before replacing a HUD or crosshair, and keeps a backup.

Everything is written to `~/Library/Application Support/WickedOldGames/Quetoo/default/`. Replaced HUD files stay beside the new
ones as `.bak`, and replaced crosshairs go to `hud-studio-backup/`.

## Build

Needs an Apple silicon Mac with macOS 15+, Xcode Command Line Tools and Blood 0.0.28.

```sh
scripts/build-macos.sh
open "build/Quetoo HUD Studio.app"
```

`scripts/verify-quetoo.sh` installs sample packs into a scratch folder and loads each one in a real local Quetoo.

See [docs/blood-macos-setup.md](docs/blood-macos-setup.md) for installing Blood, signing and notarizing.

## Credits

The fonts in `assets/fonts/` are the ones Quetoo uses, under the SIL Open Font License (see the `OFL` files beside them). The
"Quetoo Default" and "Quetoo Chrome" starting points recreate Quetoo's stock HUDs. Icons and backdrops are drawn for this app.
