# Blood on macOS: setup, capabilities and limits

Checked on 2026-12-31 with Blood 0.0.28, macOS 27.2 on Apple silicon and Xcode 27.3.

**Run here:** install, check, lint, test, build, bundle, launch and quit; canvas strokes; SVG to PNG to GPU image; a font
loaded from a file; canvas `bg` and `border`, `rotation` and `letter_spacing` having no effect.
**Everything else** comes from the `v0.0.28` source and docs. Try it before building on it, file dialogs and sliders first.

## Install

Needs macOS 15+ on Apple silicon and Xcode Command Line Tools 16.3+. No `sudo`: everything goes in `~/.blood`.

```sh
curl -fsSL https://blood-lang.org/install.sh -o install.sh   # read it, then:
sh install.sh
export PATH="$HOME/.blood/bin:$PATH"
```

`package.blood` pins `toolchain: "0.0.28"`, so any newer or older `blood` launcher switches to that version here.
If it is missing, run `blood toolchain install 0.0.28` (agents and CI are not prompted to download it).
Check with `blood --version` inside the repository: `blood 0.0.28`.

## Build, run and test

```sh
blood check && blood lint && blood test   # no window needed
scripts/build-macos.sh                    # build/Quetoo HUD Studio.app, ad-hoc signed
open "build/Quetoo HUD Studio.app"
```

Render the real app to a PNG through Metal, with no window:

```sh
"build/Quetoo HUD Studio.app/Contents/MacOS/quetoo-hud-studio" --headless-render out.png --frames 2
```

`blood build` produces a plain executable: it has no `.app`, `Info.plist`, icon or signing support.
`scripts/build-macos.sh` adds the bundle. The app links only system frameworks, so nothing is embedded.

## Sign and notarize

Only on a local Mac, never in CI.

```sh
security find-identity -v -p codesigning   # needs a "Developer ID Application" identity
xcrun notarytool --version

scripts/build-macos.sh --sign              # Developer ID, hardened runtime, secure timestamp

xcrun notarytool store-credentials <profile>                  # once, interactive, stored in the Keychain
NOTARY_PROFILE=<profile> scripts/build-macos.sh --notarize    # sign, submit, staple, assess, zip
```

The equivalent manual steps:

```sh
APP="build/Quetoo HUD Studio.app"
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" build/upload.zip
xcrun notarytool submit build/upload.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute "$APP"
```

Status: the default build launches with the hardened runtime on and needs no entitlements.
`--sign` and `--notarize` have not been run yet.

## What `pkg/ui` gives us

`pkg/ui` is a retained GPU toolkit: it draws its own controls with Metal and shapes text with CoreText.
AppKit supplies the window, menu bar, clipboard and accessibility.

| Need | Use | Notes |
|---|---|---|
| 2D canvas | `v.canvas`, `v.canvas_static` | Lines, quadratic and cubic Béziers, arcs, rings, dashes, solid or gradient triangles, clip, alpha. |
| Large meshes | `v.tris` | No 128-triangle cap. |
| Boxes | `v.rect`, `ui.Style` | Fill, border, radius, gradient, shadow, opacity, scale. |
| PNG | `image.decode`, `Window.upload_image`, `v.image` | Straight-alpha sRGB RGBA8. `image.png_encode` writes PNG. |
| SVG | `svg.render(bytes, w, h)`, then as PNG | CPU rasteriser. Zero for `w` or `h` keeps the document's proportions. |
| Text | `v.text` with `ui.Font` | A font family or file path binds with `Window.font(ui.FACE_USER, ...)`. |
| Slider | `ui.kit.slider` with `SliderSpec` | Drag, arrows, Page Up/Down, Home/End. |
| Fields, menus, tabs | `v.field`, `ui.kit.*` | Select, segments, switch, dialog, popover, tooltip and more. |
| File pickers | `ui.desktop.open_files`, `save_file` | Real `NSOpenPanel` and `NSSavePanel`, modal, filtered by extension. |
| Reveal, PNG clipboard | `ui.desktop.reveal_file`, `clipboard_write_png` | Also reads PNG and file paths. |
| Canvas input | `v.on_drag`, `v.on_input`, `v.key` | Drag start, move, end and cancel; wheel, modifiers and three buttons. |
| Colour math | `color.parse_hex`, OKLCH | `ui.Color` is linear: build it with `ui.Color.srgb`. |

Add packages with `blood pkg add NAME`, for example `svg`, `image`, `color` or `ui.desktop`.
A scratch program rendered an SVG, encoded and decoded it as PNG, uploaded it and drew it beside text in a font loaded from a file.

## Glass, blur and window chrome

Audited in the `pkg/ui` 0.0.28 source (`style.blood`, `gpu/encode.blood`, `mac/shell_mac.m`, `mac/metal_mac.m`) and tried in the
app. To read it, run `blood show ui.Style`, which prints where the package is unpacked.

| Need | What Blood has | Used for |
|---|---|---|
| `NSGlassEffectView` | `Window.set_glass(ui.GlassKnobs)`: behind the whole window, regular or clear, tinted. Before macOS 26 it falls back to `NSVisualEffectView`. | The window's backing, under the stage |
| Behind-window `NSVisualEffectView` | `GlassKnobs.frost_opacity`, `Toolbar.Unified { sidebar_w }`, `Style.vibrancy` | Not used: the scene fills the window |
| Blur of what is under a pane | `Style.frost` with `overlay: true`: a wide Gaussian, bent at the rim like thick glass | Every floating pane |
| Lit glass surface | `Style.glass` (`.Surface`, `.Pill`) and `glass_rim`: rim light, edge glow, sheen, corner catch-light, wash, prism | Every floating pane |
| Transparent title bar | Always on: `fullSizeContentView`, hidden title, native window buttons. `Toolbar.Unified` centers the buttons 26 points down. | The top row |
| Overlays | `Style.overlay` in a `v.stack`; `blocks_input` makes one modal | Panes, menus, dialogs |
| Shape and depth | `corners: .Squircle` or `.Capsule`, `shadow_*`, two-stop `gradient`, `clip_children` with a radius | Panes, stage |
| Motion | `v.spring(name, target, motion.SETTLE)`, which honors Reduce Motion | Folding panels |

What it lacks, and what the studio does instead (`src/glass.blood`):

- **No native glass per view.** `NSGlassEffectView` only sits behind the whole window. Panes use `frost` and `glass`, drawn by Metal.
- **`frost` sees only the base layer.** Other overlays under a pane are not blurred, they show through sharp. Menus and dialogs,
  which open over panes, therefore have a solid fill. Even 98% lets text ghost through, because blending is linear.
- **At most eight frosted panes a frame.** Later ones draw without blur, without a warning.
- **A glass surface has no shadow.** Its shadow values carry the rim light, so the shadow is a separate box around it.
- **Later nodes draw on top,** within the overlay layer too. Declare a menu after the rows it covers.
- **Negative padding is ignored.** To hang a wide label from a control's right edge, put it in a column as wide as the control
  with `align: .End`.
- **No blur filter for images and no radial gradient.** The out-of-focus scene is resampled down and up once, when the app starts.
- **No multi-stop gradients.** Stack two-stop ones.
- **`v.key(.Tab, ..)` replaces focus traversal.** Shift+Tab still moves focus, and each text field answers Tab itself.
- **`--headless-render` shows the blur and glass** but not `set_glass` or the window buttons. Check those with a window capture.
- **The test font is narrower than the real one.** For a row that has to fit, add up real label widths, as the dock test does.

## Limits to design around

**Rendering**

- **No text or images inside a canvas.** Layer `v.text` and `v.image` nodes over it in a `v.stack`.
- **256 strokes and 128 triangles per canvas.** Extras are dropped, and `ui.lint_layout` reports them.
  One long cubic can use 16 strokes. Split grids and guides across canvases or use `v.tris`.
- **No filled paths on a canvas.** Only triangles fill. Rasterise filled crosshair shapes with `svg`.
- **Canvas nodes ignore `bg` and `border`.** Put the canvas in a styled box.
- **Images cannot be tinted, only faded.** Quetoo colours crosshairs at draw time, so the preview must multiply the
  colour into the pixels and upload again.
- **Images are sampled linearly.** Rasterise at the exact pixel size (points times 2 on Retina). For a hard-edged zoom,
  upscale with `image.resample(.., .Nearest)` first.
- **`rotation` and `letter_spacing` do nothing on macOS.** They compile, but only Android draws them.
- **At most 1,024 uploaded images, 16,384 pixels a side.** Release old ones with `release_image`.

- **Blending is linear,** and Quetoo's is sRGB. `game_alpha` in `src/preview.blood` corrects translucent HUD colours.

**SVG** (`pkg/svg`)

- Missing: `<style>` sheets, `<text>`, `<image>`, radial gradients, masks, clip paths, filters and dashed strokes.
- It is not the renderer Quetoo uses. Final crosshairs need a check in the game.

**App structure**

- **`ui.run` exposes no window handle,** so it cannot upload images or load fonts, and sets no minimum window size.
  The app uses `ui.app.Runner`: `Runner.font`, a `min` size, and `Runner.with_window` for image uploads and the clipboard.
- **`on` stays pure.** It queues an `Effect`, and the loop around `Runner.next` carries it out, then calls `invalidate_all`.
- **Let macOS place the traffic lights:** open the window with `Toolbar.Unified`, and center the top row 26 points down.
- **Center a label with `text_trim: .Cap`** and equal padding above and below. One-sided padding pushes it off center.
- **`ui.kit` uses fixed colours and fixed segment widths.** The studio's own controls are in `src/controls.blood`.
- **A drag follows its node's key.** Key grab areas by what they stand for, not by an index that changes when things move.
- **`Env.arg(0)` is the first argument, not the program.** Find the bundle with `std.sys.Process.self_path`. Runs started from the
  checkout hide this mistake, so test with `open` or from `/`.
- **`Runner.next` sleeps until something happens.** For work that has to run soon, such as saving the draft, shorten
  `set_idle_wait_ms` while it waits.
- **A field shows the value it is given.** If `on` rejects half-typed text, the field snaps back, so keep a draft in the state.
- **`v.text` paints no `bg` or `border`.** Put it in a styled box.
- **The menu bar is fixed:** App, Edit, View and Window. There is no File menu, so Open, Save and Export need in-window
  controls plus `v.key` shortcuts.
- **Text fields own Cmd+Z while focused.** Document undo needs its own history and a `v.key` binding.

**Missing controls**

- **No colour picker.** `pkg/ui` has no colour well and no `NSColorPanel` binding. Build one from sliders, a hex field and a
  swatch, or add a small Objective-C shim through `ffi`.
- **No file drag and drop into the window.** Use the open panel, or the same kind of shim.

**Language**

- Blood is pre-alpha with no compatibility promise before 1.0. Upgrade on purpose: change the pin, run `blood pkg update`,
  `blood rewrite --to X.Y.Z`, then the checks above. Refresh the checked-in skill too (see `AGENTS.md`).
