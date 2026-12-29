#!/bin/sh
# Copy the canonical skill (skills/everything-bleeds) into the plugin and
# directory trees. Safe to run any number of times; each run replaces the
# copies so they match skills/ exactly.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SRC="$ROOT/skills/everything-bleeds"

if [ ! -d "$SRC" ]; then
    echo "sync.sh: missing $SRC" >&2
    exit 1
fi

for dest in "$ROOT/plugin" "$ROOT/directory"; do
    mkdir -p "$dest/skills"
    rm -rf "$dest/skills/everything-bleeds"
    cp -R "$SRC" "$dest/skills/everything-bleeds"
    echo "synced skills/everything-bleeds -> ${dest#"$ROOT"/}/skills/everything-bleeds"
done
