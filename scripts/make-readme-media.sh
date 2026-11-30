#!/bin/zsh
# Rebuild the README art: render the app's screens with sample data, rebuild the README page in Facet
# from design/make_readme.py, export the hero (light and dark) and screens PNGs, and record the
# "how it works" reel to MP4 and GIF. Output: docs/media/.
#
#   scripts/make-readme-media.sh [path/to/Eva-Identity.facet]
#
# Needs: a built app (scripts/build-without-xcode.sh) and the Facet CLI (`facet`).
set -euo pipefail
repo="${0:A:h:h}"
work="${EVA_BUILD_DIR:-${repo:h}/eva-build}"
doc="${1:-${EVA_DESIGN_DOC:-/Volumes/dabba/design/eva-identity/Eva-Identity.facet}}"
design="$repo/design"
media="$repo/docs/media"
renders="$design/app-renders"
mkdir -p "$media" "$renders"

echo "== app screens (sample data)"
"$work/app/eva.app/Contents/MacOS/eva" --render-ui "$renders" --demo

echo "== README page in Facet"
facet --doc "$doc" page add README >/dev/null 2>&1 || true
(cd "$design" && python3 make_readme.py) > "$work/readme.json"
facet --doc "$doc" --page README build @"$work/readme.json" --sync

echo "== stills"
facet --doc "$doc" --page README shot "Hero light" -o "$media/hero-light.png" --scale 2
facet --doc "$doc" --page README shot "Hero dark" -o "$media/hero-dark.png" --scale 2
facet --doc "$doc" --page README shot Screens -o "$media/screens.png" --scale 2

echo "== reel"
facet --doc "$doc" --page README record Reel -o "$media/how-it-works.mp4" --fps 60 --scale 2 --quality high
facet --doc "$doc" --page README record Reel -o "$media/how-it-works.gif" --fps 25 --scale 1.5 --colors 160
ls -la "$media"
