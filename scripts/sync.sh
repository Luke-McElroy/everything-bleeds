#!/bin/sh
# shim: sync skills/everything-bleeds -> plugin/ and directory/ copies.
#
# The real implementation is the Blood tool at the repository root
# (package.blood, command `sync [ROOT]`). This script tries that first and
# falls back to the original shell logic below (kept verbatim at the FALLBACK
# marker) when Blood or the root package is not available.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

# Delegation: run the Blood port from the root package. Exit 0 (synced) and
# exit 1 are passed straight through as this script's own status — including a
# `blood run` that exits 1 on a build error or other failure. Only any other
# exit (2+, e.g. usage error or crash), or a missing blood binary or root
# package (which skips this block), falls through to the original shell logic.
if command -v blood >/dev/null 2>&1 && [ -f "$ROOT/package.blood" ]; then
    rc=0
    (cd "$ROOT" && blood run -- sync "$ROOT") || rc=$?
    case "$rc" in
        0|1) exit "$rc" ;;
    esac
fi

# --- FALLBACK: original scripts/sync.sh, verbatim (tools/sync/original/sync.sh)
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
