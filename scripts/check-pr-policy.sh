#!/usr/bin/env bash
# Policy check for changes against a base ref (used by CI and upstream-sync).
#
# Usage: scripts/check-pr-policy.sh <base-ref>
#
# Lists changed files and line counts for `<base-ref>...HEAD` and fails when:
#   - any recorded behavior or harness file changed: **/cases.jsonl,
#     **/original/**, .github/workflows/**, scripts/**, AGENTS.md
#   - any changed path is outside the allowlist:
#     src/**, skills/**, plugin/**, directory/**, docs/**, examples/**,
#     tests/**, .github/upstream-state.json, .github/upstream-prompt.md,
#     README.md, LICENSE-MIT
#     (.github/upstream-state.json is allowed only as the state bump; it still
#     counts toward the file and line limits.)
#   - more than 30 files or more than 1500 changed lines (added + deleted)
#
# Exits 0 when the change is allowed, 1 on a policy violation, 2 on usage or
# git errors. Written for bash 3.2+ (macOS default bash) as well as Linux.

set -euo pipefail

MAX_FILES=30
MAX_LINES=1500

usage() {
    echo "usage: scripts/check-pr-policy.sh <base-ref>"
    echo "  checks <base-ref>...HEAD against the repository change policy"
}

if [ "$#" -ne 1 ]; then
    usage >&2
    exit 2
fi
case "$1" in
    -h|--help)
        usage
        exit 0
        ;;
esac

BASE="$1"

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "policy: not inside a git repository" >&2
    exit 2
fi
if ! git rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null; then
    echo "policy: base ref does not resolve to a commit: $BASE" >&2
    exit 2
fi
if ! git rev-parse --verify --quiet "HEAD^{commit}" >/dev/null; then
    echo "policy: HEAD does not resolve to a commit" >&2
    exit 2
fi

WORK=$(mktemp "${TMPDIR:-/tmp}/check-pr-policy.XXXXXX")
trap 'rm -f "$WORK"' EXIT

# --no-renames makes counts deterministic and treats a rename as remove + add.
git diff --name-only --no-renames "${BASE}...HEAD" > "$WORK"
FILE_COUNT=$(grep -c . "$WORK" || true)

if [ "$FILE_COUNT" -eq 0 ]; then
    echo "policy: no changed files in ${BASE}...HEAD"
    echo "policy: pass"
    exit 0
fi

# Sum added + deleted lines from numstat; binary files show "-" and count 0.
CHANGED_LINES=$(git diff --numstat --no-renames "${BASE}...HEAD" | awk '
    NF >= 3 {
        add = ($1 == "-") ? 0 : $1
        del = ($2 == "-") ? 0 : $2
        total += add + del
    }
    END { print total + 0 }
')

echo "policy: base=${BASE} head=$(git rev-parse --short HEAD)"
echo "policy: changed files: ${FILE_COUNT} (limit ${MAX_FILES})"
echo "policy: changed lines: ${CHANGED_LINES} (limit ${MAX_LINES})"

FAILED=0
fail() {
    echo "FAIL: $*"
    FAILED=1
}

while IFS= read -r f; do
    [ -n "$f" ] || continue

    # Forbidden paths: recorded ground truth, harness, workflows and agent rules.
    case "$f" in
        cases.jsonl|*/cases.jsonl)
            fail "forbidden path: $f (recorded cases are ground truth; never edit by hand)"
            continue
            ;;
        original/*|*/original/*)
            fail "forbidden path: $f (recorders and originals are ground truth; never edit in a change)"
            continue
            ;;
        .github/workflows/*|.github/actions/*)
            fail "forbidden path: $f (workflows and actions are human-owned)"
            continue
            ;;
        scripts/*)
            fail "forbidden path: $f (scripts are human-owned; policy and harness live here)"
            continue
            ;;
        AGENTS.md|*/AGENTS.md)
            fail "forbidden path: $f (agent instructions are human-owned)"
            continue
            ;;
    esac

    # Allowlist.
    case "$f" in
        src/*|skills/*|plugin/*|directory/*|docs/*|examples/*|tests/*)
            ;;
        .github/upstream-state.json)
            echo "note: $f is the allowed upstream state bump (still counted toward limits)"
            ;;
        .github/upstream-prompt.md|README.md|LICENSE-MIT)
            ;;
        *)
            fail "path outside allowlist: $f"
            continue
            ;;
    esac
done < "$WORK"

if [ "$FILE_COUNT" -gt "$MAX_FILES" ]; then
    fail "too many changed files: ${FILE_COUNT} > ${MAX_FILES}"
fi
if [ "$CHANGED_LINES" -gt "$MAX_LINES" ]; then
    fail "too many changed lines: ${CHANGED_LINES} > ${MAX_LINES} (added + deleted)"
fi

if [ "$FAILED" -ne 0 ]; then
    echo "policy: fail"
    exit 1
fi
echo "policy: pass"
exit 0
