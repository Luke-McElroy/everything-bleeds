#!/usr/bin/env bash
# Policy check for changes against a base ref (used by CI, policy.yml and upstream-sync).
#
# Usage: scripts/check-pr-policy.sh [--bot] <base-ref> [head-ref]
#        POLICY_BOT_PR=1 scripts/check-pr-policy.sh <base-ref> [head-ref]
#
# Lists changed files and line counts for `<base-ref>...<head-ref>` (head-ref
# defaults to HEAD) and fails when:
#   - any recorded behavior or harness file changed: **/cases.jsonl,
#     **/original/**, .github/workflows/**, .github/actions/**,
#     .github/upstream-prompt.md, scripts/**, AGENTS.md
#   - any changed path is outside the allowlist:
#     src/**, skills/**, plugin/**, directory/**, docs/**, examples/**,
#     tests/**, .github/upstream-state.json, README.md, LICENSE-MIT
#     (.github/upstream-state.json is allowed only as the state bump; it still
#     counts toward the file and line limits. Anything else under .github/ is
#     rejected by the allowlist, including .github/upstream-prompt.md, which
#     is human-owned.)
#   - more than 30 files or more than 1500 changed lines (added + deleted)
#   - in bot mode (--bot / POLICY_BOT_PR=1, used for the upstream-sync PR):
#     the allowlist narrows to ONLY skills/everything-bleeds/** and its
#     plugin/skills/... and directory/skills/... mirrors (plus the state bump),
#     and symlinks/submodules are rejected. A zero-approval auto-merge bot PR
#     must never patch its gate, manifests, examples, docs, or plugin manifests.
#
# Exits 0 when the change is allowed, 1 on a policy violation, 2 on usage or
# git errors. Written for bash 3.2+ (macOS default bash) as well as Linux.

set -euo pipefail

MAX_FILES=30
MAX_LINES=1500

usage() {
    echo "usage: scripts/check-pr-policy.sh [--bot] <base-ref> [head-ref]"
    echo "  checks <base-ref>...<head-ref> (default HEAD) against the repository change policy"
    echo "  --bot (or POLICY_BOT_PR=1) restricts to skill mirrors only (plus state bump) and regular files"
}

if [ "${POLICY_BOT_PR:-0}" = "1" ]; then
    BOT=1
else
    BOT=0
fi

POSITIONAL=()
for arg in "$@"; do
    case "$arg" in
        -h|--help)
            usage
            exit 0
            ;;
        --bot)
            BOT=1
            ;;
        --)
            ;;
        -*)
            echo "policy: unknown option: $arg" >&2
            usage >&2
            exit 2
            ;;
        *)
            POSITIONAL+=("$arg")
            ;;
    esac
done

if [ "${#POSITIONAL[@]}" -lt 1 ] || [ "${#POSITIONAL[@]}" -gt 2 ]; then
    usage >&2
    exit 2
fi

BASE="${POSITIONAL[0]}"
HEAD_REF="${POSITIONAL[1]:-HEAD}"

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "policy: not inside a git repository" >&2
    exit 2
fi
if ! git rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null; then
    echo "policy: base ref does not resolve to a commit: $BASE" >&2
    exit 2
fi
if ! git rev-parse --verify --quiet "${HEAD_REF}^{commit}" >/dev/null; then
    echo "policy: head ref does not resolve to a commit: $HEAD_REF" >&2
    exit 2
fi

WORK=$(mktemp "${TMPDIR:-/tmp}/check-pr-policy.XXXXXX")
trap 'rm -f "$WORK"' EXIT

# --no-renames makes counts deterministic and treats a rename as remove + add.
git diff --name-only --no-renames "${BASE}...${HEAD_REF}" > "$WORK"
FILE_COUNT=$(grep -c . "$WORK" || true)

if [ "$FILE_COUNT" -eq 0 ]; then
    echo "policy: no changed files in ${BASE}...${HEAD_REF}"
    echo "policy: pass"
    exit 0
fi

# Sum added + deleted lines from numstat; binary files show "-" and count 0.
CHANGED_LINES=$(git diff --numstat --no-renames "${BASE}...${HEAD_REF}" | awk '
    NF >= 3 {
        add = ($1 == "-") ? 0 : $1
        del = ($2 == "-") ? 0 : $2
        total += add + del
    }
    END { print total + 0 }
')

echo "policy: base=${BASE} head=$(git rev-parse --short "${HEAD_REF}") mode=$(if [ "$BOT" -eq 1 ]; then echo bot; else echo standard; fi)"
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
        .github/upstream-prompt.md)
            fail "forbidden path: $f (the upstream-sync prompt is human-owned)"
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

    # Bot mode (upstream-sync PR): only the canonical skill and its generated
    # mirrors (plus the state bump added by publish) may change in a 0-approval
    # auto-merge PR. Everything else — including src/, manifests, examples,
    # docs, README.md and plugin manifests — is outside the bot allowlist.
    if [ "$BOT" -eq 1 ]; then
        case "$f" in
            skills/everything-bleeds/*|plugin/skills/everything-bleeds/*|directory/skills/everything-bleeds/*)
                continue
                ;;
            .github/upstream-state.json)
                echo "note: $f is the allowed upstream state bump (still counted toward limits)"
                continue
                ;;
            *)
                fail "path outside upstream-sync bot allowlist: $f (only skills/everything-bleeds and its mirrors may change in a bot PR)"
                continue
                ;;
        esac
    fi

    # Standard PR allowlist.
    case "$f" in
        src/*|skills/*|plugin/*|directory/*|docs/*|examples/*|tests/*)
            ;;
        .github/upstream-state.json)
            echo "note: $f is the allowed upstream state bump (still counted toward limits)"
            ;;
        README.md|LICENSE-MIT)
            ;;
        *)
            fail "path outside allowlist: $f"
            continue
            ;;
    esac
done < "$WORK"

if [ "$BOT" -eq 1 ]; then
    # Only regular files (100644/100755) may appear in a bot diff — no symlinks (120000)
    # or gitlinks/submodules (160000).
    git diff --raw --no-renames "${BASE}...${HEAD_REF}" > "$WORK.raw"
    if awk -F '\t' '{ split($1, m, " "); if (m[2] != "100644" && m[2] != "100755") found = 1 } END { exit (found ? 0 : 1) }' "$WORK.raw"; then
        fail "symlink, submodule or non-regular file change in bot PR (only regular files allowed)"
    fi
    rm -f "$WORK.raw"
fi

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
