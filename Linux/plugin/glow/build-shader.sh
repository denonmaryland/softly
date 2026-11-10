#!/usr/bin/env bash
# Compiles glow.frag into the Qt shader bundle the plugin ships (glow.frag.qsb).
# Needs Qt's qsb (qt6-shadertools). Run after editing glow.frag; commit both.
set -euo pipefail
cd "$(dirname "$0")"
QSB=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
"$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o glow.frag.qsb glow.frag
echo "glow.frag.qsb built"
