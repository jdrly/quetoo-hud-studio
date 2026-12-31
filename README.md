# Quetoo HUD Studio

Native macOS HUD and crosshair editor for [Quetoo](https://github.com/jdolan/quetoo), written in [Blood](https://github.com/anomalyco/blood).

Exports standard Quetoo `ui/hud/<name>/` (`hud.json` + `hud.css`) packs and `pics/ch*.svg` crosshairs directly into Quetoo's user directory, strictly constrained to what Quetoo and ObjectivelyMVC actually support.

## What it does

- **HUD Studio:** start from Quetoo Default, Quetoo Chrome or Competitive Compact, or open an installed pack. Move, restyle and
  hide every widget with controls that only offer what Quetoo reads. The 16:9 preview uses Quetoo's own layout rules and fonts,
  and the game's own icons when Quetoo is installed.
- **Edit on the canvas:** drag a widget anywhere, snap it to a 4, 8, 16 or 32 pixel grid, or nudge it with the arrow keys
  (one pixel, or one grid step with Shift). Pick a group in the sidebar to move it as one. A moved widget holds on to its nearest
  screen edge, so it keeps its place at every resolution up to 4K.
- **The HUD fills the window:** the sidebar, inspector and controls are glass panes floating over the scene. Press Tab to fold both
  side panels away, or fold one with its button.
- **Nothing gets lost:** the HUD and crosshair you are working on are saved as you go and reopen with the app.
- **Crosshair Studio:** seven parametric shapes with a black outline, previewed in any color over dark, arena, bright and
  bright green enemy backdrops, at actual size too.
- **Install to Quetoo:** checks the files, writes them to Quetoo's user directory, and gives you the console command that loads
  them. It asks before replacing a HUD or crosshair, and keeps a backup.

Everything is written to `~/Library/Application Support/WickedOldGames/Quetoo/default/`. Replaced HUD files stay beside the new
ones as `.bak`, and replaced crosshairs go to `hud-studio-backup/`. The unfinished draft is kept apart from the game, in
`~/Library/Application Support/Quetoo HUD Studio/draft.json`.

## Build

Needs an Apple silicon Mac with macOS 15+, Xcode Command Line Tools and Blood 0.0.28.

```sh
scripts/build-macos.sh
open "build/Quetoo HUD Studio.app"
```

`scripts/check.sh` runs every check that needs no window. `scripts/verify-quetoo.sh` installs sample packs into a scratch folder,
loads each one in a real local Quetoo, and with ImageMagick installed also checks that dragged widgets sit on the exact pixel.

To try a build without touching your own work, give it scratch folders:

```sh
open -n "build/Quetoo HUD Studio.app" --args --user-dir /tmp/qhs-user --draft-dir /tmp/qhs-draft
```

See [docs/blood-macos-setup.md](docs/blood-macos-setup.md) for installing Blood, signing and notarizing.

## Credits

The fonts in `assets/fonts/` are the ones Quetoo uses, under the SIL Open Font License (see the `OFL` files beside them). The
"Quetoo Default" and "Quetoo Chrome" starting points recreate Quetoo's stock HUDs. The backdrops in `assets/scenes/` are Quetoo
screenshots under CC BY-SA 4.0, with credits in `assets/scenes/LICENSE.txt`. Item icons are read from your Quetoo installation;
the plain stand-ins shown without one are drawn for this app.
