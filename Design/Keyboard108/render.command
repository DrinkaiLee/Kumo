#!/bin/zsh
# Keep the previous 108-key entry point compatible with the shared renderer.
set -euo pipefail
cd -- "${0:A:h}/../.."
exec ./Design/Keyboard/render.command "${1:-$PWD/.build/Keyboard108}" 108
