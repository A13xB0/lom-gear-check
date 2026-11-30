#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
addons="${LEGENDARYMIR_ADDONS:-$HOME/.local/share/LegendaryMir/game/etc/addons}"
[ -d "$addons" ] || { echo "No addons folder at $addons (set LEGENDARYMIR_ADDONS)"; exit 1; }
rm -rf "$addons/gear_check"
cp -r "$here/gear_check" "$addons/gear_check"
echo "gear_check copied to $addons/gear_check (type /reload in the game)"
