# Quetoo HUD & Crosshair Technical Specification

This specification is the Phase 1 engineering reference for **Quetoo HUD Studio**, a native macOS HUD and crosshair editor for [Quetoo](https://github.com/jdolan/quetoo) written in [Blood](https://github.com/anomalyco/blood).

Every contract, class name, CSS property, shader formula, and failure mode in this document was verified directly against the Quetoo (`src/cgame/`, `src/client/`, `src/common/`, `src/game/`, `src/shared/`), `quetoo-data` (`target/default/pics/`), and [ObjectivelyMVC](https://github.com/jdolan/ObjectivelyMVC) (`Sources/ObjectivelyMVC/`, `Assets/`) source trees.

---

## 1. HUD Pack Contract

### 1.1 User Directory Layout

Quetoo resolves its user write directory via `SDL_GetPrefPath("WickedOldGames", PRODUCT_SHORT_NAME)` (`src/common/sys.c`). Per-game assets live under `<userDir>/<game>/`. For standard Quetoo (`default` game):

- **macOS:** `~/Library/Application Support/WickedOldGames/Quetoo/default/`
- **Linux:** `$XDG_DATA_HOME/WickedOldGames/Quetoo/default/` (or `~/.local/share/WickedOldGames/Quetoo/default/`)
- **Windows:** `%APPDATA%\WickedOldGames\Quetoo\default\`

A HUD pack named `<name>` and custom crosshairs live at:

```text
~/Library/Application Support/WickedOldGames/Quetoo/default/
  ui/
    hud/
      <name>/
        hud.json            (optional - inherits from ui/hud/default/hud.json)
        hud.css             (optional - inherits from ui/hud/default/hud.css)
        scoreboard.json     (optional - inherits from ui/hud/default/scoreboard.json)
        scoreboard.css      (optional - inherits from ui/hud/default/scoreboard.css)
        intermission.json   (optional - inherits from ui/hud/default/intermission.json)
        intermission.css    (optional - inherits from ui/hud/default/intermission.css)
    fonts/                  (optional TTF overrides - see Section 4)
      MPlusU-Bold.ttf
      BarlowCondensed-SemiBold.ttf
      Rajdhani-Bold.ttf
  pics/                     (crosshairs - see Section 5)
    ch1.svg .. ch100.svg    (or .png)
```

### 1.2 PhysFS Search Path Precedence & Multi-Game Visibility

In `src/common/filesystem.c` (`Fs_SetGame`, `Fs_AddUserSearchPath`):

1. Loose directories are mounted ahead of `.pk3` archives, so loose files always override packaged stock assets.
2. The active game's user directory (`<userDir>/<game>`) is mounted at highest priority.
3. When playing a non-default game module (`ctf`, `lithium`, `race`), `<userDir>/default` is also mounted as a fallback above the stock install paths (`Fs_SetGame`).
4. Therefore, installing a pack in `default/ui/hud/<name>/` makes it visible across `default`, `ctf`, `lithium`, and `race` (unless shadowed by a same-named pack in that game's own directory). However, a pack installed in `default/` **must only reference common HUD widget classes** (see Section 2.4), because module-specific classes are not linked into `default` and will crash `default` on load.
5. Launching Quetoo with `-w` / `--wpath <dir>` replaces `<userDir>/<game>` for both reading and writing, which is useful for automated test sandboxes.

### 1.3 Required vs. Optional Files & Inheritance

In `src/cgame/common/ui/hud/HudViewController.c`:

- **Per-file fallback:** `hudResource(hud, file)` checks `ui/hud/<hud>/<file>` via `cgi.StatFile`. If absent, it silently falls back to `ui/hud/default/<file>`. A style-only variant can ship only `hud.css` and inherit `default/hud.json`, `default/scoreboard.*`, and `default/intermission.*`.
- **Presence check:** `checkHud(hud)` checks all six filenames (`hud.json`, `hud.css`, `scoreboard.json`, `scoreboard.css`, `intermission.json`, `intermission.css`). If a non-default pack ships none of those six files, Quetoo logs `No ui/hud/<name>, using the default HUD`.
- **Load failure fallback:** `loadHud(name)` returns `NULL` if either `hud.json` or `hud.css` fails to load, and `reload()` falls back to `loadHud("default")`.
- **Scoreboard & intermission fallback:** `scoreboard.json` must instantiate a `ScoreboardView` (or subclass), and `intermission.json` must instantiate an `IntermissionView` (or subclass). If either JSON yields `NULL` or the wrong class, Quetoo logs a warning and instantiates the stock C class directly (`alloc(ScoreboardView)` / `alloc(IntermissionView)`).
- **`DEFAULT_HUD` aliasing:** When `cg_hud` is `"default"`, `hudName()` resolves to the module's `DEFAULT_HUD` macro (`"default"` for standard Quetoo/CTF/Lithium/Race, `"aces"` for Aces).

### 1.4 Discovery & Live Reload via `cg_hud`

- **Cvar:** `cg_hud` (string, `CVAR_ARCHIVE`, default `"default"`), registered in `src/cgame/common/cg_main.c`.
- **Settings UI discovery:** `CrosshairHudViewController::loadView` (`src/cgame/common/ui/controls/CrosshairHudViewController.c`) runs `cgi.EnumerateFiles("ui/hud/*", enumerateHuds, this->hud)` and adds every subdirectory basename (deduplicated, sorted alphabetically) to the HUD dropdown. Note that this enumeration runs in `loadView` when the settings view controller is constructed, not on every frame.
- **Live reload mechanism:** Every frame in `HudViewController::updateWithFrame` (`HudViewController.c:520`):
  ```c
  if (cg_hud->modified) {
    cg_hud->modified = false;
    $(self, reload);
  }
  ```
  `reload()` removes the old `hud`, `scoreboard`, and `intermission` views (which detaches their stylesheets from the window `Theme` via `View::willMoveToWindow`), reloads all six files from PhysFS, re-attaches them, re-inserts `diagnostics` into `#layout`, calls `warm()`, and runs `updateBindings(NULL)`.
- **Important live-reload caveat (`Cvar_Set_` same-value no-op):** In `src/common/cvar.c:363`, `Cvar_Set_` returns immediately without setting `var->modified = true` if the new value equals `var->string`. Re-running `cg_hud myhud` while `cg_hud` is already `"myhud"` does **nothing**. To force a live reload after editing files on disk, toggle in one console command:
  ```text
  cg_hud default; cg_hud myhud
  ```
  Because `Cbuf` executes both commands before the next `updateWithFrame`, the second assignment leaves `cg_hud->modified = true` and reloads `myhud` cleanly.

### 1.5 Stylesheet Attachment & Global Scope Caveat

When `hud`, `scoreboard`, or `intermission` is added to the window, `View::didMoveToWindow` calls `Theme::addStylesheet(self->stylesheet)`. Because `Theme` holds a single window-wide list of active stylesheets:

- Rules in `hud.css` match **sibling HUD views** (`NotifyView`, `ChatView`, `VoiceView`, `DemoControlsView`, `CameraControlsView`) even though those views are not inside `hud.json`. Stock `default/hud.css` and `chrome/hud.css` rely on this to position `NotifyView`, `ChatView`, and `VoiceView`.
- Conversely, unscoped selectors in `hud.css` (such as bare `Text { ... }` or `StackView { ... }`) will **bleed into Quetoo's menus, dialogs, and console** while in-game. Always scope HUD rules under `#hud ...` (except intentional rules targeting `NotifyView`, `ChatView`, `VoiceView`, `DemoControlsView`, or `CameraControlsView`).

---

## 2. Complete Widget & Outlet Inventory

### 2.1 Root Hierarchy & Layering

`Ui_Init` (`src/client/ui/ui_main.c`) mounts three layers under `rootViewController` (bottom to top):

1. `hudLayer` (`pointer-events: none` by default; `DemoControlsView` opts back in with `pointer-events: auto`)
2. `navigationViewController` (menus)
3. `consoleViewController` (drop-down console)

Inside `HudViewController::loadView` + `reload()` (`HudViewController.c`), child z-order (bottom to top) is:

1. `self->hud` (from `hud.json`, containing `self->diagnostics` injected into `#layout`)
2. `self->notify` (`NotifyView`)
3. `self->chat` (`ChatView`)
4. `self->voice` (`VoiceView`)
5. `self->scoreboard` (from `scoreboard.json`)
6. `self->intermission` (from `intermission.json`)
7. `self->demoControls` (`DemoControlsView`)
8. (`self->cameraControls` is added in `loadView` and sits behind `notify`..`demoControls` after `reload()` brings those to front)

HUD visibility rule (`HudViewController.c:575`):
- `self->hud` is hidden when `!editor->integer && (!cg_drawHud->integer || !ps->stats[STAT_TIME])`.
- `NotifyView`, `ChatView`, `VoiceView`, `ScoreboardView`, and `IntermissionView` are siblings of `self->hud`, so they continue showing during intermission and when `cg_drawHud` is `0`.
- When `editor` is non-zero, `HudViewController` hides every HUD element except `CrosshairView`, `FpsView`, `PingView`, and `SpectatorView` (which displays `"Editing"`). Plain `View` wrappers containing any of those four are looked through; other wrappers hide as a unit.

### 2.2 Common HUD Widget Classes (Safe for `hud.json` in All Games)

Every class below inherits from `View`, so every JSON node also accepts the base `View` inlets: `"class"` (defaults to `"View"`), `"identifier"` (string), `"classNames"` (array of strings), `"style"` (inline attribute map), and `"subviews"` (array of child nodes).

| Class | Superclass | JSON Inlets (beyond `View`) | Internal Structure / Outlets | Runtime Visibility & Behavior |
|---|---|---|---|---|
| `View` | `Object` | Base inlets only | None | Generic container, anchor, spacer, or decorative divider. |
| `StackView` | `View` | Base inlets only (`axis`, `distribution`, `spacing`, `reversed` via CSS/`style`) | None | Linear vertical or horizontal layout container. |
| `Text` | `View` | `text` (string), `color` (color), `lineWrap` (bool), `textTransform` (`none\|uppercase\|lowercase\|capitalize`) | None | Static or styled text node. Supports `^0`..`^9` color escapes, `^^` literal caret, and `:emoji:` icons. |
| `ImageView` | `View` | `image` (resource path, supports `.svg@WxH` and `@2x`), `color` (color), `mipmaps` (bool), `blend.src`, `blend.dst` (note: `blend` fields are parsed but currently marked TODO in `ImageView::render`) | None | Renders a texture/image with multiplicative `color` tinting and optional `border-radius` / `object-fit`. |
| `BlendView` | `View` | None | Creates 5 internal `ImageView` children (`BlendViewPickup`, `BlendViewQuad`, `BlendViewInvisibility`, `BlendViewInvulnerability`, `BlendViewDamage`) | Full-screen tint/flash overlay controlled by `cg_drawBlend*`. Sets inline `background-color` for liquid submersion; sets per-flash `ImageView->color.a` for pickup/damage/powerup flashes. |
| `CrosshairView` | `View` | None | Creates 1 internal `ImageView` child | Renders `pics/ch<N>` scaled, tinted, health-colored, and pickup-pulsed (Section 5). |
| `StatView` | `StackView` | `stat` (`health\|armor\|ammo`, default `health`), `caption` (string, optional) | Loads `ui/hud/StatView.json`; outlets: `#labels` (`StackView`), `#caption` (`Text.caption`), `#value` (`Text.value.number`), `#icon` (`ImageView`, init 64x64) | Hidden when `value <= 0` (or in Instagib for `armor`/`ammo`). Sets inline `color` on `#value` (White, Yellow below med, Red below low) and pulses `#icon->color.a` when low (`cg_drawVitalsPulse`). Caption stays hidden if omitted. |
| `CounterView` | `StackView` | `stat` (`frags\|deaths`, plus `captures\|assists\|score` in CTF builds; default `frags`), `caption` (string) | Loads `ui/hud/CounterView.json`; outlets: `#caption` (`Text.caption`), `#value` (`Text.value.number`) | Displays integer stat. Renders `" "` while free-spectating. Use `classNames: ["counters"]` on container to auto-hide with `#hud.spectating .counters`. |
| `TimeView` | `CounterView` | `caption` (string; inherits `CounterView` inlets) | Inherits `CounterView.json` (`#caption`, `#value`) | Visible when `cg_drawTime` != 0 (`1` = `CS_TIME` countdown, `2` = `CS_TIME_UP` countup). Strips leading `^7`. |
| `FpsView` | `CounterView` | `caption` (string) | Inherits `CounterView.json` (`#caption`, `#value`) | Visible when `cg_drawFps` != 0 (including in editor). Formats `"%3d"`. |
| `PingView` | `CounterView` | `caption` (string) | Inherits `CounterView.json` (`#caption`, `#value`) | Visible when `cg_drawPing` != 0 (including while spectating and in editor). Adds/removes `.lagging` on `#value` when `STAT_PING > cg_drawPingWarn` or within 1000ms of dropped packets. |
| `TeamScoreView` | `CounterView` | `team` (integer `1`..`4`), `caption` (string overridden by team name) | Inherits `CounterView.json` (`#caption`, `#value`) | Visible in team games (holds paired slot empty if facing team plays). Reads `CS_TEAM_STATE`. Sets inline `color` on `#value` to team color. |
| `PowerupView` | `StackView` | `powerup` (`quad\|invulnerability\|invisibility`, default `quad`) | Loads `ui/hud/PowerupView.json`; outlets: `#icon` (`ImageView`, init 64x64), `#value` (`Text.number`) | Visible when countdown > 0. Sets inline `color` on `#value` to Red below `HUD_POWERUP_LOW` (5s), else White. Adds `.iconOnly` and hides `#value` when `value < 0` (used by `TechView` and `HeldFlagView`). |
| `ItemTimerView` | `PowerupView` | `item` (`mega\|quad\|invulnerability\|invisibility`) | Inherits `PowerupView.json` (`#icon`, `#value`) | Visible when `cg_drawItemTimers` != 0 and server publishes non-zero `CS_ITEM_TIMER_*` seconds. |
| `PickupView` | `StackView` | None | Loads `ui/hud/PickupView.json`; outlets: `#icon` (`ImageView`, init 64x64), `#name` (`Text`) | Visible when `STAT_PICKUP` references a valid item. Shows item icon and name. |
| `RespawnTimerView` | `StackView` | None | Loads `ui/hud/RespawnTimerView.json`; outlets: `#text` (`Text`) | Visible when `STAT_RESPAWN > 0`. Displays `"Respawn in %d"`. |
| `WeaponBarView` | `StackView` | None | Creates `Text` (weapon name) and inner `StackView` (weapon slots). Each slot is `View.slot` containing 1 `ImageView` (init 64x64). | Visible when `Cg_UpdateSelectWeapon` returns true. Toggles `.selected` on active slot; modulates icon `color.a` (Section 6). |
| `TeamBannerView` | `View` | None | None | Visible when `STAT_TEAM` is valid (`0..MAX_TEAMS-1`). Sets inline `background-color` to team hue at alpha `0.14`. |
| `CenterPrintView` | `OverlayText` (`Text`) | Inherits `Text` | None | Shows `"Paused"` when paused, otherwise active center-print lines (hidden while scoreboard is open). |
| `TargetNameView` | `OverlayText` (`Text`) | Inherits `Text` | None | Visible when `cg_drawTargetName` != 0 and crosshair traces a living player (persists 500ms). Sets inline `color` to team color in team play; removes inline `color` otherwise so stylesheet color applies. |
| `VoteView` | `OverlayText` (`Text`) | Inherits `Text` | None | Visible when `cgameState.vote.active`. Displays initiator, vote type/arg, tallies, time left, and bound keys. |
| `SpectatorView` | `OverlayText` (`Text`) | Inherits `Text` | None | Displays `"Editing"` in editor, `"Spectating"` during free spectate, hidden otherwise. |
| `ChaseView` | `OverlayText` (`Text`) | Inherits `Text` | None | Displays `"Chasing ^7<name>"` when `STAT_CHASE` is active. |

### 2.3 Controller-Owned Views (Outside `hud.json`, Styled via CSS)

These views are instantiated directly in C by `HudViewController` and should **not** be placed in `hud.json` (except `scoreboard.json` and `intermission.json` as their own files):

| Class | Created By | Template JSON / Required Outlets | Style Source |
|---|---|---|---|
| `NotifyView` | `HudViewController::loadView` | None (subclasses `ConsoleText.live` -> `Text`) | `hud.css` (global selector `NotifyView`) |
| `ChatView` | `HudViewController::loadView` | `ui/hud/ChatView.json`: `#history` (`ConsoleText`), `#input` (`TextView`) | `hud.css` (`ChatView`, `ChatView ConsoleText`, `ChatView TextView`, `ChatView TextView.team`) |
| `VoiceView` | `HudViewController::loadView` | `ui/hud/VoiceView.json`: `#icon` (`ImageView`), `#names` (`Text`) | `hud.css` (`VoiceView`, `VoiceView ImageView`, `VoiceView Text`) |
| `DemoControlsView` | `HudViewController::loadView` | `ui/hud/DemoControlsView.json`: `#rewind`, `#stepBack`, `#play`, `#scrubber`, `#stepForward`, `#fastForward`, `#speed` | `ui/common.css` (overridable in `hud.css`) |
| `CameraControlsView` | `HudViewController::loadView` | `ui/hud/CameraControlsView.json`: `#icon` (`ImageView`), `#name` (`Text`) | `ui/common.css` (overridable in `hud.css`) |
| `DiagnosticsView` | `HudViewController::loadView` (injected into `#layout` by `reload()`) | None (subclasses `TableView`, creates cells with `.caption` and `.live`) | `hud.css` (`#hud DiagnosticsView`) |
| `ScoreboardView` | `loadScoreboard()` from `scoreboard.json` | JSON inlet `layout`: `cards` (default) or `table`. Internally creates `.title`, `.board`, `.columns`, `.rows`, `.total`, `.fields`, `.caption`, `.spectators`, `.heading`, `.line`, and `ScoreView` rows (`ui/hud/ScoreView.json` outlets: `#icon`, `#badge`, `#fill`, `#name`, `#nameColumn`, `#ping`, `#detail`, `#aside`). | `scoreboard.css` |
| `IntermissionView` | `loadIntermission()` from `intermission.json` | Internally creates `.strip`, `.outcome`, `.result`, `.prompt`, `.maps`, `.map`, `.mapshot`, `.name`, `.votes`, `.countdown`, `.stats`, `.totals`, `.total`, `.value`, `.caption`, `.weapons`, `.weapon`, `.icon`, `.weaponName`, `.accuracy`, `.damage`, `.kills`. | `intermission.css` |

### 2.4 Module-Specific HUD Widget Classes (Do NOT Use in `default/ui/hud/`)

| Class | Compiled Into | Superclass | JSON Inlets | Behavior |
|---|---|---|---|---|
| `TechView` | `ctf`, `lithium` only | `PowerupView` | None | Displays held tech icon (`STAT_TECH`) with `.iconOnly`. |
| `HeldFlagView` | `ctf` only | `PowerupView` | None | Displays carried flag icon (`ps->inventory[FLAG_*]`) pulsing alpha with `.iconOnly`. |
| `FlagStatusView` | `ctf` only | `TeamScoreView` | `team` (`1..4`) | Adds `.icon` `ImageView` above caption (`"Base"`, `"Stolen"`, `"Dropped"`) with pulsing/dimmed flag icon. |
| `RaceRunView` | `race` only | `OverlayText` | None | Run clock, checkpoint count, and 3-second milestone split deltas. |
| `SpeedView` | `race` only | `CounterView` | `caption` | Eased horizontal velocity (`#value` switches from `.number` to `.live`). |
| `RunsView` | `race` only | `CounterView` | `caption` | Displays `STAT_RACE_RUNS`. |

### 2.5 Required Identifiers, Outlets & What Breaks If Missing

1. **Root `#hud` in `hud.json`:** `HudViewController::loadHud` passes `outlets = NULL`, so omitting `"identifier": "hud"` does not crash, **but** `ui/common.css` relies on `#hud { autoresizing-mask: fill; }` and every stock rule scopes under `#hud`. Without `"identifier": "hud"`, the HUD root will not fill the window unless explicitly sized.
2. **Container `#layout` in `hud.json`:** `HudViewController::reload` calls `$(hud, descendantWithIdentifier, "layout") ?: hud`. If `#layout` is omitted, `DiagnosticsView` attaches directly to `#hud` and loses `#layout`'s edge padding.
3. **Widget template JSON outlets (HARD CRASH if missing):** `View::resolve` (`View.c:1719`) runs `assert(*outlet->view)` on every outlet. If a pack or user overrides any shared widget template (`ui/hud/StatView.json`, `CounterView.json`, `PowerupView.json`, `PickupView.json`, `RespawnTimerView.json`, `ScoreView.json`, `ChatView.json`, `VoiceView.json`, `CameraControlsView.json`, `DemoControlsView.json`) and omits or renames a required outlet `identifier`, **Quetoo immediately aborts on `assert()`**. Quetoo HUD Studio should **never** write or modify those shared template JSONs.
4. **Unknown `"class"` name in JSON (HARD CRASH):** `bindView` (`View+JSON.c:186`) runs `Class *clazz = classForName(className->chars); assert(clazz);`. Using a typo or a module-specific class (e.g., `TechView` in `default`) immediately aborts the client.
5. **Omitting optional HUD widgets in `hud.json`:** Safe. Because `HudViewController` resolves no widget outlets in `hud.json`, omitting e.g. `TeamBannerView`, `PickupView`, `FpsView`, or `PingView` cleanly removes that widget with no error.

### 2.6 Complete Runtime Dynamic CSS Classes Inventory

Verified by grepping every `addClassName` / `removeClassName` call across `src/cgame/common/ui/hud/` and game HUD files:

| Dynamic Class | Applied To | Condition |
|---|---|---|
| `spectating` | Root `#hud` (`HudViewController.c`) | `STAT_SPECTATOR && !STAT_CHASE` (free spectator; hides `.counters` in stock CSS) |
| `paused` | Root `#hud` (`HudViewController.c`) | `cgi.client->paused` (enlarges `#centerPrint` in stock CSS) |
| `selected` | `WeaponBarView` slot `View.slot` (`WeaponBarView.c`) | Currently highlighted/selected weapon slot |
| `lagging` | `PingView` `#value` `Text` (`PingView.c`) | `STAT_PING > cg_drawPingWarn` or packet dropped within last 1000ms |
| `iconOnly` | `PowerupView` (`PowerupView.c`) | `value < 0` (no numeric timer, e.g. `TechView`, `HeldFlagView`) |
| `team` | `ChatView` `#input` `TextView` (`ChatView.c`) | Team chat (`sayTeam`) mode active |
| `odd` | `ScoreView` (`ScoreboardView.c`) | Alternate rows in scoreboard column for zebra striping |
| `self` | `ScoreView` (`ScoreView.c`) | Row representing the local player |
| `fields` | `ScoreView` and table header (`ScoreboardView.c`, `ScoreView.c`) | Scoreboard in `table` layout mode |
| `victory` / `defeat` | `IntermissionView` `.result` `Text` (`IntermissionView.c`) | Practice match outcome |

**Critical finding - no `.low` CSS class exists:** Neither `StatView` nor `PowerupView` adds a `.low` (or `.medium`) CSS class. Instead, C code writes `color` directly into the `#value` text's inline `view->style`:
- `StatView` (`StatView.c:167-177`): White normally, Yellow below `HUD_HEALTH_MED` (75) or `HUD_ARMOR_MED` (50), Red below `HUD_HEALTH_LOW` (25), `HUD_ARMOR_LOW` (25), or the active weapon's ammo pickup `quantity` for ammo.
- `PowerupView` (`PowerupView.c:134`): Red below `HUD_POWERUP_LOW` (5 seconds), else White.
- Because inline `view->style` is merged **after** all stylesheets (`View::applyTheme`), **CSS rules cannot override the text color of `StatView` values, `PowerupView` values, `TeamScoreView` values, `TeamBannerView` background, or `TargetNameView` when team-tinted**.

---

## 3. Exact Supported ObjectivelyMVC CSS Subset

All findings below are verified against `Style.c`, `Stylesheet.c`, `Selector.c`, `SelectorSequence.c`, `SimpleSelector.c`, `Theme.c`, `View.c`, `View+JSON.c`, `StackView.c`, `Text.c`, `Font.c`, `ImageView.c`, `Control.c`, `Colors.c`, `Renderer.c`, `Renderer.frag.glsl`, and `Assets/stylesheet.css`.

### 3.1 Lexer, Parser & Value Syntax Rules

- **Comments:** Only C-style `/* ... */` block comments are stripped (`Style.c:stripComments`). `//` comments are **not** supported and corrupt selectors/declarations.
- **Mandatory trailing semicolons:** `Style.c:parse` commits a `property: value` pair **only** on `;`. If the last declaration before `}` omits `;`, it is **silently dropped**.
- **Unitless numbers only:** `Style.c:parseValue` tokenizes whitespace/comma-separated values and parses pure numbers with `NumberFormatter`. Writing `px`, `%`, `deg`, `em`, or `rem` (e.g., `font-size: 24px;`) parses the token as a `String` instead of a `Number`, causing `bindInteger` (`cast(Number, obj)`) to **abort/crash at runtime**.
- **Shorthand expansion (`Style.c:118`):** Exactly four shorthands exist, and each accepts **either 1 number (splat) or the exact longhand count**:
  - `padding`: 1 number or 4 numbers (`top right bottom left`) -> expands to `padding-top`, `padding-right`, `padding-bottom`, `padding-left`.
  - `corner-cut`: 1 number or 4 numbers (`topLeft topRight bottomRight bottomLeft`) -> expands to `corner-cut-top-left`, `corner-cut-top-right`, `corner-cut-bottom-right`, `corner-cut-bottom-left`.
  - `min-size`: 1 number or 2 numbers (`w h`) -> expands to `min-width`, `min-height`.
  - `max-size`: 1 number or 2 numbers (`w h`) -> expands to `max-width`, `max-height`.
  - **Crash trap:** 2-value or 3-value `padding` (e.g., `padding: 10 20;`) or `corner-cut` fails shorthand expansion and falls through to `bindRectangle`, which runs `assert(array->count == 4)` and **crashes**. Always emit 1 value or all 4 values.
- **Enum bitmasks:** Enum attributes (`autoresizing-mask`, `alignment`, `font-style`, `state`) accept pipe-separated combinations via Objectively's `valueof()`, e.g., `autoresizing-mask: contain | width;`.
- **Colors (`View+JSON.c:bindColor`, `Colors.c`):**
  - 6-digit hex `#rrggbb` (alpha defaults to `ff`) or 8-digit hex `#rrggbbaa`. **3-digit `#rgb` and 4-digit `#rgba` are NOT supported** and silently return transparent black `{0, 0, 0, 0}`.
  - Case-insensitive named colors from `Colors.c` (standard CSS X11 color names plus `charcoal` and `transparent`). Unknown names silently return opaque black `{0, 0, 0, 255}`.
  - Literal `none` (leaves the field unchanged).
  - 4-number list `r g b a` (each `0..255`, or `0.0 < c < 1.0` scaled by 255; note `1` is treated as `1/255`, not `255`, so always prefer `#rrggbb` / `#rrggbbaa`).

### 3.2 Selectors, Combinators, Pseudo-Classes & Specificity

- **Simple selectors (`SimpleSelector.c`):**
  - Universal: `*` (specificity `0`)
  - Type (exact C class name, matches subclasses via superclass walk!): e.g. `View`, `StackView`, `Text`, `StatView`, `CounterView` (specificity `1 + inheritance_depth_to_View`: `View=1`, `Text=2`, `StackView=2`, `ImageView=2`, `StatView=3`, `CounterView=3`, `PowerupView=3`, `WeaponBarView=3`, `TimeView=4`, `ItemTimerView=4`, `PingView=4`, `FpsView=4`)
  - Class: `.foo` (specificity `10`)
  - ID: `#foo` (specificity `100`)
  - Pseudo-class: `:foo` (specificity `10`)
- **Combinators (`SelectorSequence.c`, `Selector.c`):**
  - Selector list: `,`
  - Descendant: `A B`
  - Child: `A > B`
  - Sibling: `A ~ B` (note: `View::enumerateSiblings` iterates *all* siblings except self, not only preceding ones)
  - Adjacent: `A + B` (note: `View::enumerateAdjacent` checks both `index - 1` and `index + 1`)
- **Supported pseudo-classes:**
  - On all `View`s (`View.c:1317`): `:first-child`, `:last-child`, `:nth-child(even)`, `:nth-child(odd)`, `:hover`.
    - **0-indexed parity gotcha:** `View.c:1325` tests `(indexOfObject & 1) == 0` for `:nth-child(even)` (indices 0, 2, 4...) and `& 1` for `:nth-child(odd)` (indices 1, 3, 5...) - the opposite of 1-indexed web CSS.
  - On `Control` subclasses (`Control.c:156`): `:highlighted`, `:disabled`, `:selected`, `:focused`, `:single`, `:multiple`.
- **Specificity gotcha:** Because a type selector scores `1 + depth_to_View`, `#hud Text` scores `100 + 2 = 102`, which beats a bare `#targetName` (`100`). Any rule overriding `#hud Text` must either include `#hud` (e.g., `#hud #targetName`, score `200`) or carry higher specificity.
- **Cascade order (`Theme.c:computeStyle`):**
  1. ObjectivelyMVC built-in `Assets/stylesheet.css`
  2. Quetoo `ui/common.css`
  3. Game module stylesheet (`Cg_Stylesheet()`, if any)
  4. Active view stylesheets in attachment order (`hud.css`, `scoreboard.css`, `intermission.css`)
  5. Inline `view->style` (from JSON `"style": { ... }` or C runtime calls like `setVisibility` / `addColorAttribute`) - always wins over every stylesheet rule.

- **Equal weights have no order.** `Selector::compareTo` answers "same" for equal specificity and `Array::sort` uses `qsort_r`,
  which isn't stable. When two rules of equal weight set one property on one view, either can win. Specificity also only counts
  inside one stylesheet: a later stylesheet always beats an earlier one.

- **Negative padding works, but never on its own.** `sizeThatFits` clamps to `min-size`, so padding that sums below minus the
  content's size collapses the view. A matched pair (`padding: 0 -20 0 20`) shifts content without changing its size. Checked in
  the game to the pixel.

### 3.3 Complete Supported Property Reference

#### `View` Properties (All Widgets)

| Property | Value Type / Syntax | Default (`stylesheet.css`) | Notes |
|---|---|---|---|
| `alignment` | `none`, `top`, `middle`, `bottom`, `left`, `center`, `right`, `top-left`, `top-center`, `top-right`, `middle-left`, `middle-center`, `middle-right`, `bottom-left`, `bottom-center`, `bottom-right`, `internal` | `none` | Positions a view inside its superview's padded bounds (or cross-axis inside a `StackView`). `internal` excludes the view from `visibleSubviews` and ignores superview padding. |
| `autoresizing-mask` | `none`, `width`, `height`, `fill`, `fit`, `contain` (combinable with `\|`, e.g., `contain \| width`) | `none` | `fill` = `width \| height` (matches superview bounds). `contain` / `fit` makes the view a container whose `sizeThatFits` wraps its `visibleSubviews` + `padding`. |
| `width`, `height` | integer (logical px) | `0` | Explicit `frame.w` / `frame.h`. |
| `left`, `top` | integer (logical px) | `0` | Explicit `frame.x` / `frame.y`. Overruled (with a warning) if horizontal/vertical `alignment` is set! |
| `min-width`, `min-height`, `min-size` | integer / `w h` | `0` | Lower bound on `resize` and `sizeThatFits`. |
| `max-width`, `max-height`, `max-size` | integer / `w h` | `0` (`0` = unbounded) | Upper bound on `resize` and `sizeThatFits`. |
| `padding`, `padding-top`, `padding-right`, `padding-bottom`, `padding-left` | integer or 4 integers (`t r b l`) | `0` | Interior inset on containers. **Ignored by `Text`** (`Text::sizeThatFits` returns raw glyph size without padding; put padding on a wrapper `View`/`StackView`). |
| `stretch` | `true` / `false` | `false` | Inside a `StackView` with `distribution: default`, distributes leftover primary-axis space across `stretch: true` children. |
| `visibility` | `unspecified`, `visible`, `hidden` | `unspecified` | `hidden` skips drawing **and** excludes the view from `visibleSubviews`, collapsing its space in `StackView` and `contain` containers (acts like CSS `display: none`). |
| `clips-subviews` | `true` / `false` | `false` | Scissors subviews to this view's `clippingFrame`. |
| `pointer-events` | `auto`, `none` | `auto` | Controls hit testing (`hudLayer` sets `none`; `DemoControlsView` sets `auto`). |
| `background-color` | color | `transparent` | Solid fill or gradient start color. |
| `background-gradient-color` | color | `transparent` | Gradient end color (when non-zero alpha, draws a 2-stop linear gradient from `background-color` to `background-gradient-color`). |
| `background-gradient-angle` | integer (degrees) | `0` | Clockwise from south (`Renderer.c:165`): `0` = top-to-bottom, `90` = left-to-right, `180` = bottom-to-top, `270` = right-to-left. |
| `border-color` | color | `transparent` | Stroke color. |
| `border-width` | integer | `0` | Uniform stroke width on all sides. **Grows outward** from `frame` (`View.c:1553`). |
| `border-radius` | integer | `0` | Uniform corner radius on all 4 corners (SDF anti-aliased in `Renderer.frag.glsl`). Also rounds `ImageView` textures. **Disabled whenever `corner-cut` is non-zero.** |
| `corner-cut`, `corner-cut-top-left`, `corner-cut-top-right`, `corner-cut-bottom-right`, `corner-cut-bottom-left` | integer or 4 integers (`tl tr br bl`) | `0` | Pulls each corner inward horizontally along X, slanting the full height of the side edge into a 4-vertex polygon. Leaves the rounded-rect shader path, so `border-radius` does not apply while active. |

#### `StackView` Properties

| Property | Value Type / Syntax | Default | Notes |
|---|---|---|---|
| `axis` | `vertical`, `horizontal` | `vertical` | Primary stacking axis. |
| `distribution` | `default`, `fill`, `fill-equally` | `default` | `default`: natural sizes (plus `stretch`). `fill`: scales children proportionally to fill available space. `fill-equally`: each child gets `max(available / count, natural)`. |
| `spacing` | integer | `0` | Gap in logical pixels between consecutive visible subviews. |
| `reversed` | `true`, `false` | `false` | Reverses visual order of subviews along `axis` (used by `chrome/hud.css` to put `StatView` icon on the left of labels). |

#### `Text` Properties

| Property | Value Type / Syntax | Default | Notes |
|---|---|---|---|
| `color` | color | `ghostwhite` | Text foreground color (overridden by `^0`..`^9` escapes or C inline styles). |
| `font-family` | string (unquoted, spaces allowed) | `Coda` | Must exactly match a pre-registered family name (Section 4). |
| `font-size` | integer (logical points) | `16` | Opened at `size * pixelDensity` in `SDL3_ttf`. |
| `font-style` | `regular`, `bold`, `italic`, `underline`, `strikethrough` | `regular` | Applied via `TTF_SetFontStyle` (synthetic bold/italic if the TTF only has one weight). |
| `text-transform` | `none`, `uppercase`, `lowercase`, `capitalize` | `none` | ASCII-only transform (`(uc & 0x80) == 0`); preserves `^N` color escapes and `:icon:` names. |

#### `ImageView` & `Control` Properties

| Class | Property | Value Type / Syntax | Default |
|---|---|---|---|
| `ImageView` | `object-fit` | `fill`, `cover` | `fill` |
| `Control` (e.g. `ChatView TextView`, `DemoControlsView Button`) | `bevel`, `bevel-dark-color`, `bevel-light-color`, `selection` | `bevel: none\|inset\|outset`; `selection: none\|single\|multiple` | `none`, `black`, `silver`, `single` |

### 3.4 Standard Web CSS Features That DO NOT EXIST in ObjectivelyMVC

Verified absent from `Style.c`, `Selector.c`, `View.c`, `StackView.c`, `Text.c`, and `Renderer.c`:

- **Layout:** `display` (`flex`, `grid`, `block`, `inline`, `inline-block`, `none`), `flex`, `flex-direction`, `flex-wrap`, `justify-content`, `align-items`, `align-self`, `gap`, `row-gap`, `column-gap`, `grid-template-*`, `float`, `clear`.
- **Box model & positioning:** `margin` (`margin-top/right/bottom/left`), `box-sizing`, `position` (`absolute`, `relative`, `fixed`, `sticky`), `right`, `bottom`, `z-index`, `overflow`, `overflow-x`, `overflow-y`.
- **Units & functions:** `px`, `%`, `em`, `rem`, `vh`, `vw`, `deg`, `calc()`, `min()`, `max()`, `clamp()`, `var(--*)`, `rgb()`, `rgba()`, `hsl()`, `hsla()`, `linear-gradient()`, `radial-gradient()`, `url()`.
- **Colors:** 3-digit `#rgb` and 4-digit `#rgba` hex shorthand.
- **Visual effects:** `opacity` (`View->alpha` is C-only, never bound from stylesheets), `box-shadow`, `text-shadow`, `filter`, `backdrop-filter`, `transform`, `transition`, `animation`, `@keyframes`, `mix-blend-mode`, `outline`.
- **Borders & backgrounds:** per-side borders (`border-top`, `border-left`, etc.), `border-style` (`dashed`, `dotted`, `solid`), 4-value per-corner `border-radius`, `background-image`, `background-size`, `background-position`, `background-repeat`.
- **Typography:** `font-weight` (`400`, `700`, etc.), `line-height`, `letter-spacing`, `word-spacing`, `text-align`, `text-decoration`, `white-space`, `text-overflow`, `vertical-align`.
- **At-rules & selectors:** `@font-face`, `@media`, `@import`, `@supports`, `:root`, `!important`, `[attr]` attribute selectors, `:not()`, `:is()`, `:where()`, `:before`/`:after`, `:nth-child(An+B)` formulas.

---

## 4. Fonts & Limitations

### 4.1 Complete Registry of Pre-Registered Font Families

ObjectivelyMVC's `Font::fontWithAttributes` (`Font.c:195`) looks up `family` **only** in its static in-memory `_cache` dictionary populated by `Font::cacheFont(data, family)` in C. There is no `@font-face`, no system font / Fontconfig lookup, and no on-demand filesystem loading by CSS family name.

| Exact `font-family` Name | Registered By | Backing Asset | Render Path & Characteristics | PhysFS Overridable? |
|---|---|---|---|---|
| `Coda` | ObjectivelyMVC (`Font.c:initialize`) | Embedded `coda.ttf.h` | Proportional (`SDL3_ttf` texture per `Text`). Default UI font (`DEFAULT_FONT_FAMILY`, 16pt). | **No** (compiled into binary) |
| `Share Tech Mono` | ObjectivelyMVC (`Font.c:initialize`) | Embedded `shareTechMono.ttf.h` | Fixed-width (`TTF_FontIsFixedWidth` -> automatically uses bitmap glyph sheet via `Font+Bitmap.c`). Fast for per-frame changing values (`.live`: FPS, notify, chat, diagnostics, speed). | **No** (compiled into binary) |
| `M PLUS U` | Quetoo (`cg_ui.c:Cg_InitUi`) | `ui/fonts/MPlusU-Bold.ttf` | Proportional TTF with tabular digits and unmarked zero. Used by `default` HUD `.number` and `chrome` `#stats .number`. | **Yes** |
| `Barlow Condensed` | Quetoo (`cg_ui.c:Cg_InitUi`) | `ui/fonts/BarlowCondensed-SemiBold.ttf` | Condensed proportional TTF. Used for HUD `.caption` and general HUD `Text`. | **Yes** |
| `Rajdhani` | Quetoo (`cg_ui.c:Cg_InitUi`) | `ui/fonts/Rajdhani-Bold.ttf` | Geometric display numerals (used by `chrome` HUD `.number`). Note: digits are **not** tabular (`1` is ~2/3 the width of `0`), so centered ticking values will shift horizontally unless given a fixed container width or switched to `M PLUS U` / `Share Tech Mono`. | **Yes** |

*(Game-specific note: the `aces` module additionally registers `Stardos Stencil`, `Libre Franklin`, and `Libre Franklin SemiBold` in `src/cgame/aces/cg_module.c`. They are unavailable in `default`/`ctf`/`lithium`/`race`.)*

### 4.2 Why Arbitrary `font-family` Names Fail

If a stylesheet writes `font-family: Helvetica;` (or mis-capitalizes `M plus u`):

1. `Font::fontWithAttributes` misses `_cache` and logs `Helvetica-<size>-<style> not found`.
2. It returns `Font::defaultFont()`, which is hardcoded to `Coda-16-regular` at pixel density `1.0` (`Font.c:167`).
3. Both the requested `font-size` and `font-style` are **lost** on fallback (everything snaps to 16pt regular Coda).

### 4.3 PhysFS TTF Override Mechanism & Caveats

A user or HUD pack installer can replace any of Quetoo's three PhysFS-loaded fonts by placing a `.ttf` file at:

- `~/Library/Application Support/WickedOldGames/Quetoo/default/ui/fonts/MPlusU-Bold.ttf`
- `~/Library/Application Support/WickedOldGames/Quetoo/default/ui/fonts/BarlowCondensed-SemiBold.ttf`
- `~/Library/Application Support/WickedOldGames/Quetoo/default/ui/fonts/Rajdhani-Bold.ttf`

**Caveats:**
1. **Not live-reloaded by `cg_hud`:** `Cg_CacheFont` runs inside `Cg_InitUi()` (startup, game change, or `r_restart`). Replacing a `.ttf` requires `r_restart` or restarting Quetoo.
2. **Global side effect:** Overrides replace that font family across the entire client (menus, scoreboard, intermission, and all other HUDs using that family), not just one HUD pack.
3. **Only 3 overridable slots:** `Coda` and `Share Tech Mono` are compiled into ObjectivelyMVC and cannot be shadowed via PhysFS.
4. **Recommendation for HUD Studio v1:** Restrict the HUD CSS font selector to the 5 verified families (`M PLUS U`, `Barlow Condensed`, `Rajdhani`, `Share Tech Mono`, `Coda`) by default, and gate TTF slot replacement behind an explicit advanced warning dialog noting restart + global UI impact.

---

## 5. Crosshairs (Part of the HUD)

### 5.1 Asset Discovery, Slot Range & Format Priority

- **Slot range:** `cg_drawCrosshair` is clamped to `[0, 100]` (`CrosshairView.c:201`). `0` disables the crosshair; integers `1` through `100` load `pics/ch<N>`. Stock `quetoo-data` ships `pics/ch1.svg` through `pics/ch6.svg`, leaving slots `ch7`..`ch100` open for custom crosshairs (and `ch1`..`ch6` overridable via loose files in `<userDir>/default/pics/`).
- **Loading priority (`Cg_LoadImageScaled` in `cg_ui.c:36` + `Img_LoadSurface` in `common/image.c:61`):**
  1. First attempts `pics/ch<N>.svg` via `Image::imageWithSVG(svg, len, MVC_PixelDensity(window) * scale)`.
  2. If `.svg` is absent or fails, falls back to `cgi.LoadSurface("pics/ch<N>")`, which probes `.svg`, `.png`, `.jpg`, `.tga` in order and wraps the resulting `SDL_Surface` with `scale = 1.0`.
- **Critical filename crash hazard (`CrosshairHudViewController.c:31-40`):**
  The Settings UI enumerates `pics/ch*` and executes:
  ```c
  intptr_t value = strtol(name + Str_Length("ch"), NULL, 10);
  assert(value);
  ```
  Any file matching `pics/ch*` whose suffix does not parse to a non-zero integer (for example `pics/ch0.svg`, `pics/ch_draft.svg`, `pics/ch-backup.png`) triggers **`assert(value)` and crashes Quetoo** when opening Settings -> Crosshair & HUD. HUD Studio must strictly enforce `^ch([1-9]|[1-9][0-9]|100)\.(svg|png)$` and avoid creating both `.svg` and `.png` for the same slot (which produces duplicate dropdown entries).

### 5.2 `256x256` Coordinate Convention & HiDPI Scaling

All six stock crosshairs in `quetoo-data` (`target/default/pics/ch1.svg`..`ch6.svg`) use:

```xml
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
```

In `cg_hud.h` and `CrosshairView.c`:
- `CROSSHAIR_SCALE = 0.125f` (`1/8`).
- Effective layout scale: `scale = cg_drawCrosshairScale * 0.125f`.
- **For SVGs:** `Cg_LoadImageScaled` rasterizes the SVG via `SDL3_image` (`IMG_LoadSizedSVG_IO`) at `intrinsicSize * pixelDensity * scale` physical pixels, and stores `image->scale = pixelDensity * scale`. `Image::size` returns `(surface->w / image->scale) = 256` logical units, and `CrosshairView` resizes its `ImageView` to `256 * scale = 32 * cg_drawCrosshairScale` logical points. Result: a `256x256` SVG renders at `32x32` logical points at scale `1.0` (up to `128x128` at max scale `4.0`) at **exact native HiDPI pixel resolution** with zero blurry upscaling.
- **For PNGs:** `Image::initWithSurface` sets `image->scale = 1.0`, so `CrosshairView` sizes it to `pngWidth * 0.125 * cg_drawCrosshairScale` logical points. A `256x256` PNG therefore matches the exact same `32x32` logical size as a `256x256` SVG (a `64x64` PNG would appear 4x too small at `8x8` logical points).

### 5.3 Multiplicative RGB Tinting (Outlines & Colors)

In ObjectivelyMVC's fragment shader (`Assets/Renderer.frag.glsl:59`):

```glsl
out_color = in_color * texture(tex, in_texcoord);
```

Where `in_color` is `CrosshairView->imageView->color` (normalized RGBA):
- **`#ffffff` (white) geometry** multiplies cleanly to `in_color`, taking 100% of `cg_drawCrosshairColor` or `cg_drawCrosshairHealth` tint and `cg_drawCrosshairAlpha`.
- **`#000000` (black) geometry** multiplies to `(0, 0, 0, in_color.a)`, staying **solid black** regardless of crosshair color or health tint, while still fading with `cg_drawCrosshairAlpha` and pickup pulse alpha. This is the exact mechanism for crisp black outlines and drop-contrast borders around white crosshair shapes.
- **Intermediate grey / partial `fill-opacity`** (as used in `ch2.svg`'s `fill-opacity="0.45"`): scales luminance or alpha proportionally under tinting.
- **Editor note:** When `editor` cvar is non-zero, `CrosshairView` forces `color = Vec4_One()` (opaque white).

### 5.4 Crosshair Cvars & Runtime Behavior

| Cvar | Default | Range / Format | Exact Behavior (`CrosshairView.c`) |
|---|---|---|---|
| `cg_drawCrosshair` | `1` | `0..100` (clamped) | `0` disables; `1..100` loads `pics/ch<N>`. |
| `cg_drawCrosshairScale` | `1` | `0.0..4.0` (clamped) | Multiplies `CROSSHAIR_SCALE` (`0.125`). Triggers SVG re-rasterization when modified. |
| `cg_drawCrosshairColor` | `"default"` | `"default"` or 6/8-char hex `rrggbb` / `rrggbbaa` (no `#`) | Parsed via `Color_Parse`. `"default"`, invalid strings, or pure black (`000000`) fall back to white (`ffffff`). |
| `cg_drawCrosshairAlpha` | `1.0` | float `0.0..1.0` | Multiplies final `color.w` (after pulse). |
| `cg_drawCrosshairPulse` | `1` | `0` or `1` | On any `STAT_PICKUP` change, runs a 300ms sine pulse: `scale += sin(frac * pi) * 0.125`, `color.w += sin((frac - 1) * pi) * 0.5`. |
| `cg_drawCrosshairHealth` | `0` | `0..5` | Overrides `color.rgb` based on `STAT_HEALTH` (supersedes `cg_drawCrosshairColor` when non-zero): `0` off, `1` red->white (0..100), `2` red->white->green (0..100..200), `3` red(<=20)->yellow(<=70)->white(<=100), `4` red->yellow->white->green, `5` white(<=100)->green(100..200). |

### 5.5 Crosshair Live Reload Behavior

`CrosshairView::updateBindings` (`CrosshairView.c:197`) reloads `pics/ch<N>` from PhysFS **only** when `cg_drawCrosshair->modified || cg_drawCrosshairScale->modified` (or on map load, when `Cg_LoadMedia` sets `cg_drawCrosshair->modified = true`). Because `Cvar_Set_` ignores setting the same value, live-reloading an edited `pics/ch7.svg` in-game requires toggling:

```text
cg_drawCrosshair 0; cg_drawCrosshair 7
```

---

## 6. Weapon Bar & Ammo Limitations

### 6.1 How `WeaponBarView` Works

In `src/cgame/common/ui/hud/WeaponBarView.c` and `src/cgame/common/cg_weapon.c`:

- **DOM structure:** `WeaponBarView` (a `StackView`) creates two children:
  1. `Text` (`this->name`): displays the currently highlighted weapon's name (uppercase in stock CSS).
  2. `StackView` (`this->slots`): contains one `View.slot` per carried weapon (`ps->inventory[WEAPON_FIRST + i] > 0`), rebuilt whenever the carried-weapon set changes.
  3. Each `View.slot` contains **only one child**: an `ImageView` initialized to `64x64` (`HUD_PIC_HEIGHT`) showing `gameItemDefs[tag].icon` (loaded from the Theme icon atlas via `Cg_HudImage`).
- **Styling hooks:** `WeaponBarView` toggles `.selected` on the active `View.slot`. Stock `default/hud.css` lays slots out horizontally at `bottom-center`; `chrome/hud.css` lays them out vertically along `middle-right` by setting `axis: vertical;` on `#hud #weaponBar > StackView`.
- **Opacity modulation:** Each frame while visible, `WeaponBarView` writes `icon->color.a` directly:
  - Selected slot icon alpha = `alpha * 255`
  - Unselected slot icon alpha = `alpha * cg_selectWeaponAlpha * 255`

### 6.2 Keeping the Weapon Bar Permanently Visible (Cvar Workaround & Caveats)

The weapon bar is driven by `Cg_UpdateSelectWeapon` (`cg_weapon.c:375`) and four `CVAR_ARCHIVE` cvars:

| Cvar | Default | Meaning |
|---|---|---|
| `cg_selectWeaponInterval` | `750` (ms) | Duration the bar stays open after a weapon change. |
| `cg_selectWeaponDelay` | `250` (ms) | Delay before a scroll selection issues `use <weapon>`. |
| `cg_selectWeaponFade` | `200` (ms) | Fade-out window at the end of `cg_selectWeaponInterval` (clamped to `[0, interval]`). |
| `cg_selectWeaponAlpha` | `0.5` | Relative opacity of unselected weapon icons. |

To keep the weapon bar visible without fading:

```text
cg_selectWeaponInterval 86400000
cg_selectWeaponFade 0
cg_selectWeaponAlpha 1
```

**Verified engine caveats:**
1. **No true always-on mode:** `Cg_UpdateSelectWeapon` keeps `cgameHudState.weapon.time = 0` at match/life start and resets it to `0` on death (`PM_DEAD`) or spectating without a weapon. Even with a 24-hour `cg_selectWeaponInterval`, the bar only appears **after the player's first weapon switch (or scroll) each life**.
2. **`uint32_t` wraparound trap:** `cgameHudState.weapon.time` is computed as `cgi.client->unclampedTime + cg_selectWeaponInterval->integer` (`uint32_t`). Setting an excessive interval near `INT32_MAX` can overflow `uint32_t` and immediately hide the bar. `86400000` (24 hours) is safe.

### 6.3 Per-Weapon Ammo Count Limitation (Protocol vs. HUD Widget Layer)

Understanding the exact boundary here prevents wasted design work:

- **Wire protocol (`src/shared/shared.h:519-525`, `src/game/common/g_client_stats.c:588`):** Unlike legacy Quake 2 / early Quetoo (where `PlayerState.stats` only carried active-weapon ammo `STAT_AMMO` and an owned-weapons bitmask `STAT_WEAPONS`), current Quetoo's `PlayerState` **does** replicate `int16_t inventory[MAX_INVENTORY]` (indexed by `GameItemTag`) over the wire in full via delta compression.
- **Hard HUD-pack limitation (C widget layer):** Despite `ps->inventory[]` existing in `PlayerState`, **a `hud.json` + `hud.css` HUD pack still CANNOT display per-weapon ammo counts** because:
  1. `StatView` (`StatView.c:145`) only supports `stat: "health" | "armor" | "ammo"`, and `"ammo"` calls `Cg_ActiveAmmo(ps)` which reads **only** the active weapon's ammo (`ps->inventory[cgameWeapons[active].ammoTag]`).
  2. `WeaponBarView` (`WeaponBarView.c:77-94`) builds each slot strictly as `View.slot > ImageView` in C with no ammo `Text` subview and no JSON template or inlets.
  3. `CounterView` (`CounterView.c:30-37`) only binds `STAT_FRAGS`, `STAT_DEATHS` (and in CTF: `STAT_CAPTURES`, `STAT_ASSISTS`, `STAT_SCORE`), not `ps->inventory[]`.
- **Consequence for Quetoo HUD Studio:** Do **not** offer a "per-weapon ammo numbers on weapon bar" toggle in v1. It cannot be represented in `hud.json` / `hud.css` without an upstream Quetoo C change to `WeaponBarView.c` (or a new inventory-bound widget class).

---

## 7. Recommended v1 Blood App Architecture

Blood (`anomalyco/blood`) provides a native GPU-rendered macOS desktop UI package (`pkg/ui`, Elm-style `draw` + `on` state machine), vector/SVG utilities (`pkg/svg`), color math (`pkg/color`), JSON `@derive` code generation, injectable file system services (`std.sys.Fs` + `std.sys.MemFs`), and property/model-checking tests (`pkg/verify`).

### 7.1 Workspace Layout (Screens & Panels)

A single-window macOS studio split into two top-level modes (tab bar or segmented mode switcher):

1. **HUD Studio Mode**
   - **Left Sidebar (Pack & Tree):**
     - Pack switcher (detect existing packs in Quetoo's user dir, duplicate `default` or `chrome` starter presets, create new pack).
     - Constrained widget outline (only legal common HUD widgets + grouping `View`/`StackView` containers; toggle visibility/presence of optional widgets; lock `#hud` and `#layout` roots).
   - **Center Viewport (Live 16:9 / 16:10 / Ultrawide Preview Canvas):**
     - Renders the HUD model over selectable Quetoo-like dark/bright/midtone backdrop scenes.
     - Interactive **Simulation Bar** at top/bottom of canvas: sliders/toggles for Health (`0..200`), Armor (`0..200`), Active Weapon + Ammo, Powerup timers, Item timers, Pickup toast, Respawn timer, Ping (normal vs lagging), FPS, Spectating, Paused, Team Play (0/2/4 teams), Weapon Bar open/closed, Chat/Notify/Voice preview, and Crosshair overlay.
     - Toggleable **Scoreboard** (`cards` vs `table`) and **Intermission** preview modes when editing optional `scoreboard.css` / `intermission.css`.
   - **Right Inspector (Constrained Property Editor):**
     - Only exposes properties that exist in ObjectivelyMVC for the selected widget class:
       - Layout: `alignment` (9-grid picker), `autoresizing-mask`, `axis`, `distribution`, `spacing`, `reversed`, `padding` (1 or 4 values), `min-width`/`min-height`/`width`/`height`.
       - Surface: `background-color` (`#rrggbbaa`), optional gradient (`background-gradient-color` + `background-gradient-angle`), `border-color` + `border-width`, and a mutually exclusive shape selector (**Rounded** `border-radius` OR **Angled Cut** `corner-cut`, automatically enforcing that they do not combine).
       - Typography (on text-bearing widgets): dropdown locked to the 5 verified families (`M PLUS U`, `Barlow Condensed`, `Rajdhani`, `Share Tech Mono`, `Coda`), `font-size`, `font-style`, `text-transform`, and `color` (disabled with explanation note on `StatView`/`PowerupView`/`TeamScoreView` `#value` where C inline styles take precedence).
2. **Crosshair Studio Mode**
   - **Left Sidebar:** Slot selector (`ch1`..`ch100`, highlighting stock `ch1`..`ch6` vs custom user slots) + primitive layers list (Dot, Cross Lines, T-Cross, Circle, Ring, Chevron, Custom Path).
   - **Center Viewport:** Zoomed `256x256` vector canvas with pixel-grid snap + real-size `32x32` (at `1.0x`) preview over dark/light/textured backgrounds, live multiplicative tint preview (`cg_drawCrosshairColor` + `cg_drawCrosshairHealth` slider + `cg_drawCrosshairAlpha` + `cg_drawCrosshairScale` + pickup pulse animation).
   - **Right Inspector:** Primitive geometry (thickness, gap, length, radius), outline toggle (`#000000` stroke behind `#ffffff` fill), opacity, and exact SVG preview.
3. **Export & Live-Reload Drawer / Modal**
   - One-click **Export to Quetoo** (atomic write to `~/Library/Application Support/WickedOldGames/Quetoo/default/`).
   - Copyable in-game console commands (`cg_hud default; cg_hud <name>`, `cg_drawCrosshair 0; cg_drawCrosshair <N>`, weapon bar persistence cvars) and optional validation report.

### 7.2 Safe Data Model (Invalid Packs Unrepresentable)

Avoid editing raw freeform CSS/JSON as the source of truth. Instead, store a typed **Project Document** (saved as a project `.qhs.json` or reconstructed from exported packs) that compiles deterministically into valid Quetoo files:

```text
HudProject
  ├── meta: { name: ValidPackName, targetGame: DefaultCommon, basePreset: Default | Chrome }
  ├── theme:
  │     ├── baseFont: RegisteredFontFamily (enum of 5)
  │     ├── numberFont: RegisteredFontFamily
  │     ├── liveFont: RegisteredFontFamily
  │     └── palette: { surface, surfaceGradient, border, accent, text, caption } (RGBA8)
  ├── layoutPadding: EdgeInsets4 (u16 x 4)
  ├── widgets: Map<WidgetId, WidgetNode>
  │     ├── WidgetKind (closed enum of Section 2.2 common classes only)
  │     ├── layout: { alignment: Alignment9, autoresizing: AutoresizingFlags,
  │     │             axis?, distribution?, spacing?, reversed?, padding: EdgeInsets4,
  │     │             minSize?, maxSize?, explicitSize?, left?, top? }
  │     ├── surface: { bg: RGBA8, gradColor?: RGBA8, gradAngle: i16,
  │     │              borderWidth: u16, borderColor: RGBA8,
  │     │              shape: Sharp | Rounded(u16) | CornerCut(u16, u16, u16, u16) }
  │     └── typography?: { family: RegisteredFontFamily, size: u16, style: FontStyle,
  │                        transform: TextTransform, color: RGBA8 }
  ├── siblingStyles: { notify, chat, voice }
  ├── scoreboard?: { layout: Cards | Table, styles }
  ├── intermission?: { styles }
  └── crosshairs: Vec<CrosshairDoc>
        ├── slot: u8 (1..100)
        └── primitives: Vec<CrosshairPrimitive> (256x256 space; white tintable / black outline)
```

**Deterministic emitters:**
- `emit_hud_json(project) -> String`: always roots at `{"class": "View", "identifier": "hud", ...}` with `"identifier": "layout"` child; emits only verified class names and inlets.
- `emit_hud_css(project) -> String`:
  - Scopes every HUD rule under `#hud` (except `NotifyView`, `ChatView`, `VoiceView`) so rules never bleed into menus and always outrank `#hud Text`.
  - Always emits unitless integers, `#rrggbbaa` 8-digit hex colors, 4-value `padding`/`corner-cut`, and a trailing `;` on every declaration.
  - Never emits `border-radius` on a rule with non-zero `corner-cut`.
  - Never emits `padding` directly on a `Text` / `OverlayText` node (wraps it in an anchor `View` container automatically, matching Quetoo's `#centerPrintAnchor` / `#chaseAnchor` pattern).
  - Never emits `left`/`top` alongside conflicting horizontal/vertical `alignment`.
- `emit_crosshair_svg(doc) -> String`: always emits `width="256" height="256" viewBox="0 0 256 256"`, clean `<g>`, `<rect>`, `<circle>`, `<path>` primitives compatible with `SDL3_image`'s NanoSVG/plutosvg rasterizer, using `#ffffff` for tintable fill and `#000000` for outlines.

### 7.3 Live Preview Fidelity Rules

To guarantee "what you see in Studio matches Quetoo pixel-for-pixel":

1. **Exact ObjectivelyMVC layout pass:** Implement a pure Blood layout solver mirroring `View::sizeThatFits`, `View::layoutSubviews`, and `StackView::layoutSubviews`:
   - `StackView` measures visible children (`visibility != hidden`), sums along `axis` with `spacing`, applies `distribution` (`default` + `stretch`, `fill`, `fill-equally`), honors `reversed`, and aligns cross-axis.
   - `Text` returns raw glyph bounds without `padding`.
   - `border-width` expands outward from `frame`.
   - `corner-cut` clips/draws a 4-vertex polygon with horizontal corner insets along X and disables `border-radius`.
   - Gradients interpolate clockwise from south (`dx = sin(a), dy = cos(a)`, `0` = top-to-bottom, `90` = left-to-right), matching `Renderer.c:gradientColor`.
2. **Bundled real fonts:** Bundle the exact OFL/open-licensed TTFs used by Quetoo (`MPlusU-Bold.ttf`, `BarlowCondensed-SemiBold.ttf`, `Rajdhani-Bold.ttf`, `Coda`, `Share Tech Mono`) so glyph metrics (especially Rajdhani's non-tabular `1` vs `0` and `M PLUS U` tabular digits) match in-game widths.
3. **Simulated C runtime overrides:** Mirror Quetoo's hardcoded inline color rules in the preview (e.g. `StatView` turning Yellow < 75/50 and Red < 25 with icon pulse, `PowerupView` turning Red < 5s, `TeamBannerView` tinting at 0.14 alpha, `WeaponBarView` modulating unselected icon alpha by `cg_selectWeaponAlpha`) so the user immediately sees what C controls vs what CSS controls.
4. **Multiplicative crosshair shader:** Preview crosshairs using `out_rgb = tex_rgb * tint_rgb` and `out_a = tex_a * tint_a` so black outlines and white tintable fills behave identically to `Renderer.frag.glsl`.

### 7.4 Export Validation & Automated Test Strategy

Run a standalone **Validator** (`validate_pack(files) -> Vec<Diagnostic>`) before writing to disk (and expose it as a unit/property-tested Blood module using `std.sys.MemFs`):

| Check | Severity | Prevents |
|---|---|---|
| Valid JSON syntax in `hud.json` / `scoreboard.json` / `intermission.json` | Error | Silent fallback to default HUD |
| Root `hud.json` has `identifier == "hud"` and descendant `identifier == "layout"` | Error / Warn | Broken `autoresizing-mask: fill` / misplaced `DiagnosticsView` |
| Every `"class"` in `hud.json` is in the verified common class allowlist (rejects typos and `ctf`/`lithium`/`race`-only classes for `default` packs) | Error | **Hard `assert(clazz)` crash** in `View+JSON.c` |
| `scoreboard.json` root class is `ScoreboardView`; `intermission.json` root class is `IntermissionView` | Error | Fallback warning |
| Every CSS declaration ends with `;`, contains no `//` comments, and uses only properties in the Section 3.3 allowlist | Error | Silently dropped rules or dead web CSS |
| Zero CSS unit suffixes (`px`, `%`, `em`, `deg`) on numeric properties; `padding` and `corner-cut` have 1 or 4 integer values; `min-size`/`max-size` have 1 or 2 | Error | **Hard `cast(Number)` / `assert(count == 4)` crash** in `View+JSON.c` |
| Every hex color is 6 or 8 hex digits (`#rrggbb` / `#rrggbbaa`); named colors are in `Colors.c` table | Error | Silent transparent/opaque black fallback |
| Every `font-family` is one of the 5 pre-registered Quetoo + ObjectivelyMVC families | Error | Silent fallback to 16pt regular `Coda` |
| No `padding` on `Text`/`OverlayText` nodes; no `left`/`top` paired with conflicting `alignment`; no `border-radius` paired with non-zero `corner-cut`; no unscoped selectors outside `#hud` / allowed sibling classes | Warning | Layout mismatch or menu CSS bleed |
| Crosshair filename matches `^ch([1-9]\|[1-9][0-9]\|100)\.(svg\|png)$`; no duplicate `.svg`+`.png` for the same slot; SVG has `width="256" height="256" viewBox="0 0 256 256"` | Error | **Hard `assert(value)` crash** in `CrosshairHudViewController` or wrong crosshair size |
| Pack never writes into shared template JSONs (`ui/hud/StatView.json`, etc.) | Error | Risk of outlet `assert()` crash |

**Testing with Blood:**
- Use `provide { std.sys.MemFs }` to test full pack export, diffing, atomic swap, backup, and rollback without touching the real macOS `~/Library/Application Support/` directory.
- Use Blood property-based tests (`mut random: std.Tape`) to fuzz `HudProject` and `CrosshairDoc` states and assert that `emit_*` **always** produces zero validator errors across all generated models.
- Optionally support an automated macOS integration smoke test that launches Quetoo with `--wpath <temp_sandbox> +set cg_hud <name>` to confirm zero `MVC_LogWarn` / `MVC_LogError` / `Cg_Warn` lines in console output.
