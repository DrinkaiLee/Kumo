#!/bin/zsh
# Build only the standalone design study, without starting Kumo or accessing hardware.
set -euo pipefail
cd -- "${0:A:h}/../.."
output="${1:-$PWD/.build/Keyboard}"
work="$(mktemp -d "${TMPDIR:-/tmp}/KumoKeyboard.XXXXXXXX")"
trap 'rm -f -- "$work/render"; rmdir -- "$work"' EXIT
swiftc -O Sources/Kumo/UI/Layout/{Geometry,Projection}.swift Sources/Kumo/Catalog/MeshData.swift \
    Sources/Kumo/UI/Keyboard/Keyboard{Layout,Model,VisibleEdges,Legends,Artwork}.swift \
    Design/Keyboard/{Vector,main}.swift -o "$work/render"
if (( $# > 1 )); then
    "$work/render" "$output" "$2"
else
    "$work/render" "$output"
fi
