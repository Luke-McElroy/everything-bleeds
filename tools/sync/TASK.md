# TASK: `scripts/sync.sh` to Blood

- **Unit**: `scripts/sync.sh` in `original/sync.sh` (verbatim copy of the original shell script)
- **End state**: `cli` — the repository-root Blood package (`package.blood`, `src/`) builds to the
  `everything-bleeds` binary (`blood build --release` / `blood build -o everything-bleeds .`) with
  commands `sync [ROOT]` and `verify [ROOT]`; `ROOT` defaults to the current directory. The
  original `scripts/sync.sh` stays as a shim (delegates to the Blood port, embedded original logic
  as fallback) until the user cuts over
- **Recorded behavior**: `cases.jsonl`, 3 cases, written by `original/record.sh` (never edit it by
  hand; to add a case, add its fixture there and run it again)
- **Recorder**: `original/record.sh` — runs `original/sync.sh` against fixture copies of a repo
  skeleton in `mktemp -d` scratch roots (the real `plugin/` and `directory/` are never touched), and
  writes `cases.jsonl`
- **Port**: repo-root package per Lane 1 — `sync [ROOT]` reproduces the original copy behavior;
  `verify [ROOT]` is new tool behavior, not part of this recording
- **Harness**: `scripts/sync.sh` shim — from the repo root, if `blood` and root `package.blood`
  exist it runs `blood run -- sync "$ROOT"` and passes exit 0/1 through; otherwise (or on any other
  exit such as a build error) it falls back to the original shell logic kept verbatim after the
  `FALLBACK` marker
- **Done when**: `blood check`, `blood lint` and `blood test` pass at the repo root; the built
  `everything-bleeds` binary's `sync` reproduces all 3 recorded cases in `cases.jsonl` end to end
  (CI's `sync-cases` job runs `python3 scripts/check_sync_cases.py ./everything-bleeds
  tools/sync/cases.jsonl`, which rebuilds each recorded fixture, runs the built binary's `sync`
  there and compares exit, stdout, stderr and the produced `plugin/`/`directory/` trees to the
  recorded case); the built binary's `sync` leaves the git tree clean (no diff in
  `plugin/`/`directory/`), and `verify` reports ok. There is no `case NN` test under
  `tools/sync/src/` and no `everything-bleeds gate tools/sync` (that layout does not exist): the
  recorded cases are checked by the CI replay script, not by a fake gate.

## Notes

What the recording revealed:

- **Order**: destinations are processed `plugin` then `directory`; stdout is exactly these two
  lines, one per destination, in that order:
  `synced skills/everything-bleeds -> plugin/skills/everything-bleeds` and
  `synced skills/everything-bleeds -> directory/skills/everything-bleeds` (case 01, 03). The
  destination path is printed relative to ROOT.
- **Exact-match replacement**: each destination's `skills/everything-bleeds` is removed and
  re-copied, so stale files disappear, old files are overwritten, and nested files are copied
  (cases 01, 03). `mkdir -p` creates `skills/` in a destination tree that does not exist yet
  (case 01). Unrelated files in `plugin/` and `directory/` are left alone (case 03).
- **Missing canonical**: if `skills/everything-bleeds` is not a directory, nothing is created,
  stderr is the single line `sync.sh: missing <ROOT>/skills/everything-bleeds`, exit code 1
  (case 02). `<ROOT>` is the absolute repo root path; the recorder replaces the scratch-root path
  with the literal `<ROOT>` so the case is machine-independent.
- **Case shape**: `ok` cases carry `ok.exit`, `ok.stdout` (list of lines), `ok.stderr` (list of
  lines), `ok.matches_canonical` (byte-identical copy check per destination) and `ok.files`
  (every file under `plugin/` and `directory/` after the run, keyed `<dest>/<relative path>`,
  with content). The failing case (02) uses the skill's `error` field: `error` is the exact
  stderr text, with `exit`, `stdout`, `stderr` and `files` beside it. List fields are lines
  without trailing newlines; the original prints each line with `\n`.
- **ROOT**: the original derives ROOT from `dirname "$0"/..` (the repository root, resolved).
  The Blood `sync [ROOT]` takes ROOT as an optional argument so the shim can pass the repo root
  regardless of the caller's cwd; behavior is the same root either way.
- **Shim fallback**: the shim treats exit 0 and exit 1 from `blood run -- sync` as the port's
  answers (so case 02's stderr is not duplicated), and falls back to the embedded original on
  any other exit or when `blood`/`package.blood` is absent.
- **CI replay**: `scripts/check_sync_cases.py` rebuilds each case's scratch root from the case's
  own `args` (`canonical`, optional `pre`), runs `<binary> sync <root>`, normalizes the scratch
  root to `<ROOT>` like `record.sh`, and compares exit, stdout, stderr, the `plugin/`/`directory/`
  trees and `matches_canonical` to `ok` (or to the failing case's `error`, `exit`, `stdout`,
  `stderr` and `files`). It is the CI `sync-cases` job; run it after building:
  `python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl`. The original
  recorder can still be re-run with `./everything-bleeds record tools/sync` (it finds
  `original/record.sh`).

Open gaps (no case reaches them):

- **Coverage layout:** `tools/sync` is a recording unit, not a Blood package: it has no
  `package.blood` and no `src/*_tests.blood`, so the 3 cases cannot be named `case 01`/`02`/`03`
  in `blood test`, and `everything-bleeds coverage`/`gate` cannot run on `tools/sync`. The cases
  are validated instead by the CI `sync-cases` job replaying them with
  `scripts/check_sync_cases.py` against the built binary (and that script can be run locally). Do
  not add a fake gate or synthetic test files under `tools/sync` to make coverage pass; the
  integration replay is the honest check.
- File permissions, ownership, symlinks and empty directories inside the canonical skill: the
  recorder compares file contents and paths only (`cp -R` preserves mode; not recorded).
- Roots whose path contains spaces, quotes or non-ASCII: the recorder's `mktemp -d` root is
  ASCII and space-free.
- Unwritable destination or failing `cp`/`rm` (original `set -eu` aborts with the tool's own
  stderr and exit code; exact text is platform-dependent, so not recorded).
- `verify [ROOT]` and the built binary's own error output for bad arguments are new tool
  behavior, not recorded here.
- The shim's delegation branch could not be run against a real `blood` here (`blood` is not on
  `PATH` in this environment); it was checked with `sh -n` and a stub `blood` for exit 0, 1 and 3.
