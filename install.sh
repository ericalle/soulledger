#!/bin/sh
# Copies the SoulLedger addon into the WoW Forever AddOns folder.
# Usage: ./install.sh        WOW_DIR overrides the default /Applications/World of Warcraft
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
WOW="${WOW_DIR:-/Applications/World of Warcraft}"
dest="$WOW/_forever_/Interface/AddOns/SoulLedger"
mkdir -p "$dest"
rsync -a --delete --exclude '.DS_Store' "$HERE/SoulLedger/" "$dest/"
echo "installed -> $dest"
