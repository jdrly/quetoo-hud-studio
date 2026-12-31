#!/bin/zsh
# Install sample packs with the built app, load each one in a real local Quetoo, and check its log.
#
#   scripts/verify-quetoo.sh [folder]     default: /tmp/qhs-verify (emptied first)
#
# Quetoo runs windowed and muted, with the folder standing in for its user directory (-w), so your
# own configuration, HUDs and crosshairs are never touched.
#
# Environment:
#   QUETOO    quetoo binary (default: ~/.cache/quetoo-mac-deps/bin/quetoo)
#   DATA      quetoo game data (default: the share folder Quetoo downloads to)
#   MAP       map to load (default: edge)
set -euo pipefail

die() { print -u2 -r -- "verify-quetoo: $*"; exit 1; }

ROOT=${0:A:h:h}
APP="$ROOT/build/Quetoo HUD Studio.app/Contents/MacOS/quetoo-hud-studio"
QUETOO=${QUETOO:-$HOME/.cache/quetoo-mac-deps/bin/quetoo}
DATA=${DATA:-$HOME/Library/Application Support/WickedOldGames/Quetoo/share}
DIR=${1:-/tmp/qhs-verify}
[[ -x $APP ]] || die "build the app first: scripts/build-macos.sh"
[[ -x $QUETOO ]] || die "no quetoo at $QUETOO: set QUETOO"
[[ -d $DATA/default ]] || die "no game data at $DATA: set DATA"
[[ ! -e $DIR || -e $DIR/.qhs-verify ]] || die "$DIR exists and wasn't made by this script"

rm -rf "$DIR"
mkdir -p "$DIR"
touch "$DIR/.qhs-verify"
# Run from elsewhere: the app has to find its fonts in its own bundle, not in the checkout.
(cd / && "$APP" --user-dir "$DIR" --write-samples)

packs=(qhs-my-hud qhs-my-chrome qhs-compact qhs-moved)
# `wait` holds the script for one frame.
frames() { repeat $1 print -r -- wait; }
{
  print -r -- 'set cl_maxFps 60; set s_volume 0; set sv_public 0; set r_screenshotFormat png; set cg_drawFps 1; set cg_drawPing 1'
  print -r -- 'set cg_selectWeaponInterval 86400000; set cg_selectWeaponFade 0; set cg_selectWeaponAlpha 1'
  print -r -- "set g_cheats 1; map ${MAP:-edge}"; frames 300
  print -r -- join; frames 100
  print -r -- 'echo qhs-weapon; give all'; frames 300
  # The weapon bar and the ammo count only show after a switch.
  print -r -- 'cg_weaponNext'; frames 600
  print -r -- 'echo qhs-crosshair'
  print -r -- 'set cg_drawCrosshair 0; set cg_drawCrosshair 99; set cg_drawCrosshairScale 2'; frames 10
  for p in $packs; do
    print -r -- "echo qhs-load-$p"
    print -r -- "set cg_hud default; set cg_hud $p"; frames 90
    print -r -- r_screenshot; frames 200
    print -r -- "echo qhs-loaded-$p"
  done
  print -r -- 'echo qhs-done; quit'
} > "$DIR/autoexec.cfg"

"$QUETOO" -p "$DATA" -w "$DIR" +set r_fullscreen 0 +set r_windowWidth 1920 +set r_windowHeight 1080 > "$DIR/run.log" 2>&1 &
pid=$!
for _ in {1..180}; do
  kill -0 $pid 2>/dev/null || break
  sleep 1
done
if kill -0 $pid 2>/dev/null; then
  kill $pid
  die "Quetoo didn't finish in 3 minutes: see $DIR/run.log"
fi
code=0
wait $pid || code=$?
(( code == 0 )) || die "Quetoo exited with $code: see $DIR/run.log"

log="$DIR/run.log"
grep -q qhs-done "$log" || die "Quetoo stopped early: see $log"
[[ ! -e $DIR/crash.log ]] || die "Quetoo crashed: see $DIR/crash.log"
for p in $packs; do grep -q "qhs-loaded-$p" "$log" || die "$p never loaded: see $log"; done
shots=("$DIR"/screenshots/*.png(N))
(( ${#shots} == ${#packs} )) || die "expected ${#packs} screenshots, found ${#shots}"
# Everything printed while the packs and the crosshair load has to be free of complaints.
if sed -n '/qhs-weapon/,/qhs-done/p' "$log" | grep -iE 'unknown command|warn|error|fail|assert|not found|using the default|ui/hud/.*(missing|invalid)'; then
  die "Quetoo complained while loading the packs: see $log"
fi

# The moved widgets have to sit where the studio drew them, to the pixel. Colours mark them.
if whence -p magick >/dev/null; then
  shot=$shots[-1]
  read -r pw ph <<< "$(magick identify -format '%w %h' "$shot")"
  (( pw % 1920 == 0 )) || die "expected a 1920 point wide window, got $pw pixels"
  k=$(( pw / 1920 ))
  "$APP" --locate-samples "1920x$(( ph / k ))" | while read -r color x y w h; do
    # Text sits inside each block, so its outer bounds are the widget's frame.
    # Look a little around it only: the map has bright colours of its own.
    left=$(( x > 40 ? (x - 40) * k : 0 )) top=$(( y > 40 ? (y - 40) * k : 0 ))
    found=$(magick "$shot" -alpha off -crop "$(( (w + 80) * k ))x$(( (h + 80) * k ))+$left+$top" +repage -fuzz 2% -fill black +opaque "#$color" -format '%@' info:)
    want="$(( w * k ))x$(( h * k ))+$(( x * k - left ))+$(( y * k - top ))"
    [[ $found == "$want" ]] || die "#$color is at $found, expected $want: see $shot"
    print -r -- "placed: #$color at $x,$y"
  done
else
  print -r -- "skipped the position check: it needs ImageMagick"
fi
print -r -- "ok: Quetoo loaded ${#packs} packs and ch99.svg with no warnings"
print -r -- "screenshots: $DIR/screenshots"
