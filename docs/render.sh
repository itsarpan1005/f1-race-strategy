#!/usr/bin/env bash
# Requires Node, Inkscape, Inter, Barlow Condensed and DejaVu Sans Mono.
set -euo pipefail
cd "$(dirname "$0")"
node layout.js
for i in 1 2 3; do
  inkscape "sheet$i.svg" -w 2400 --export-filename="telemetry$i.png"
done
