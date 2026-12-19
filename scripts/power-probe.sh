#!/bin/zsh
# Run from a terminal on the main display. Uses the app's read-only SMC client.
set -euo pipefail
cd "${0:A:h}/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/probe"; rmdir "$tmp"' EXIT
swiftc Sources/EdgeCompanion/Telemetry/SMC.swift scripts/power-probe/main.swift -o "$tmp/probe"
"$tmp/probe" "$@"
