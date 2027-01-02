# How it works

How Everything Bleeds checks a Blood port, what each step decides, and where its limits are. Back to the [README](../README.md). Setup: [docs/install.md](install.md). Worked example: [examples/hello](../examples/hello).

## The pipeline

```
profile ──> analyze ──> record ──> port ──> blood test ──> check + lint ──> blood build ──> blood bench
where the    what to      cases.jsonl  Blood in   one test per   compiler, effects,   the binary,    is it
time goes    port first   from the     src/       recorded case  style and dead code  runnable       actually
                          original                                                                   faster?
```

`record` runs the original program on chosen inputs and saves what each call returns or
fails with. `port` is the Blood implementation in `src/`. `blood test` replays every recorded
case against the port. `blood check` and `blood lint` are Blood's own gates. The loop is done
when `blood test`, `blood check` and `blood lint` all pass and every recorded case has a
passing test; `everything-bleeds gate <unit-dir>` runs those checks plus that coverage check in
one command. `gate` requires `cases.jsonl`; only `gate --allow-no-cases <unit-dir>` skips that
requirement (for a package with no recorded cases) and prints `coverage: skipped (no
cases.jsonl)`. Callers keep the original beside the port until you say cut over.

`blood --help` and `blood guide` are the reference for Blood's commands. The repository's own
tool, `everything-bleeds`, is a small Blood CLI. It keeps the
generated copies in sync (`sync`, `verify`) and carries a checker for the `cases.jsonl`
convention: `record`, `coverage`, `diff-cases` and `gate` work on any unit directory (built once
from a checkout of this repository and put on `PATH`). The checker is optional; without it the
same steps run as the recorder with its runtime and plain `blood` commands. The skill in
[`skills/everything-bleeds/`](../skills/everything-bleeds/) holds the loop and the language notes
for an agent.

## Codebase

The repository is written in Blood and checked by its own loop: the sync tool is a Blood port
tested against recorded cases, and the worked example is a further recording.

| Path | What it is |
| --- | --- |
| `package.blood`, `src/main.blood` | The root Blood package: the `everything-bleeds` CLI — repository commands `sync` and `verify`, and unit checker commands `coverage`, `diff-cases`, `record` and `gate`. Build with `blood build -o everything-bleeds .`. |
| `tools/sync/` | The recording unit for the sync port: `original/` (the original shell behavior), `cases.jsonl` (ground truth for the sync port, never edited by hand), `TASK.md`. |
| [`skills/everything-bleeds/`](../skills/everything-bleeds) | The canonical skill: `SKILL.md`, `whole-app.md`, `new-app.md` and `languages/`. Edit here. |
| [`plugin/`](../plugin), [`directory/`](../directory) | Generated copies of the skill, written by `sync`. Do not edit by hand. |
| [`scripts/sync.sh`](../scripts/sync.sh) | Shim that calls the Blood tool, so existing habits keep working. |
| [`examples/hello/`](../examples/hello) | The worked port: Node `pageWindow` recorded into 12 cases (`examples/hello/cases.jsonl`, ground truth for `page_window`) and ported to Blood. |

`tools/sync/cases.jsonl` is the ground truth for the sync port and `examples/hello/cases.jsonl`
for the `page_window` port. Neither is edited by hand; changing one means changing the recorder
and re-recording.

## The loop

| Step | Command or tool | What it does |
| --- | --- | --- |
| 0. Profile | the original's own profiler (`node --cpu-prof`, `python3 -m cProfile`, `go test -bench . -cpuprofile`, `perf` for Rust) | Where the original spends its time on a real workload; record the workload, machine and numbers as the baseline. Use it to find hot code worth moving; code that is not hot is not worth porting. `blood profile <entry>` profiles a Blood build, not the original — it is for profiling the port later (step 8). |
| 1. Read and plan | `blood map --outline`, `blood show --docs <sym>`, your editor | Read the original unit, list its entry points, inputs and failure modes, and pick one unit you can verify on its own. Write the task for the port (`TASK.md`, like the one in [examples/hello](../examples/hello/TASK.md)): unit, end state, recorded behavior, port files, done criteria, known gaps. |
| 2. Record | `everything-bleeds record <unit-dir>`, or a script you keep beside the original (`original/record.mjs` in the example) run with its runtime | Runs the original on a chosen list of inputs and writes one line per case to `cases.jsonl`: `{id, fn, args, ok}` or `{id, fn, args, error}`. Choose boundaries, empty and zero, one past the end, both-invalid ordering, and every branch. `everything-bleeds record` supports `original/record.mjs`, `record.py`, `record.go` and `record.sh` only (looked up in that order). It backs up a previous `cases.jsonl` to the sibling `.cases.jsonl.record-backup`, refuses to run while a stale backup from an interrupted run exists (and says how to restore or remove it), and serializes concurrent `record` runs with a lock. It deletes `cases.jsonl` before each of the two recorder runs and requires the recorder to recreate it, validates the result as strict UTF-8 (non-UTF-8 output is malformed, never decoded lossily) and checks the two runs are byte-identical before it prints `recorded: N cases`, `stable: yes` and `changed since previous: A added, R removed, C changed` (or `previous: none` when there was no prior file, `previous: not valid UTF-8` when the prior file was not UTF-8). Recorder runs have a 600-second timeout, overridable with `EVERYTHING_BLEEDS_TIMEOUT_SEC`; on timeout Blood kills the recorder's process group. On a recorder failure, timeout, missing recreation, malformed recording or unstable pair of runs it restores the previous `cases.jsonl` byte-for-byte (or removes a partial new one) and exits 1. Only `cases.jsonl` is backed up and restored; other files the recorder writes are the recorder's own business. Without the tool, run the recorder twice yourself: `node original/record.mjs`. **Rust recorders use this manual double run:** `everything-bleeds record` does not support `original/record.rs`; run `cargo run --example record` twice and compare the two `cases.jsonl` files (see [`languages/rust.md`](../skills/everything-bleeds/languages/rust.md)). |
| 3. Port | `src/<unit>.blood` | Write the Blood version. Give each public item `pub`, state effects with `needs` and `fails`, and keep the recorded error text reachable (the example's `PageError.message`). `blood guide language`, `blood guide effects` and `blood guide std` are offline references. |
| 3. Tests | `src/<unit>_tests.blood` | One test per recorded case, named after its case id (`test "case 04: ..."`). `blood test` runs sibling `*_tests.blood` files against the code they reach. |
| 4. Test | `blood test` | The main verification step. A fresh run over the example reports `picked=12 passed=12 failed=0`. A failure names the test and the source line. |
| 5. Check | `blood check` | Compiler and effect checks: types, `needs`/`fails`, ownership. |
| 6. Lint | `blood lint` (preview fixes with `blood lint --fix --dry-run`) | Style, naming and dead-code findings. |
| 6b. Gate | `everything-bleeds gate <unit-dir>` (falls back to `blood test`, `blood check`, `blood lint`) | One command for coverage, then `blood test`, `blood check` and `blood lint` in that order. The unit directory and its `package.blood` (or `workspace.blood`) must exist (`gate: missing <path>` otherwise), `blood` is checked once before the steps (its `--version` exit status must be 0), and every runtime path ends with `gate: pass` or `gate: fail`. `cases.jsonl` is required unless `--allow-no-cases` is passed with no cases file (`coverage: skipped (no cases.jsonl)`); unknown flags or a wrong argument count exit 2. A failing child step prints its full captured stdout and stderr in labelled blocks and the remaining steps still run; preflight, coverage and missing-package failures stop the gate. `blood test` must actually run tests: zero tests executed (`executed=0`) or any skipped test (`skipped>0`, as `@skip` or a `@target` exclusion produces) fails the gate, so no case test can be excluded from the run. Each `blood` child step has a timeout of 600 seconds, overridable with the `EVERYTHING_BLEEDS_TIMEOUT_SEC` environment variable; a timed-out step fails and its output is reported like any other failed step. `coverage` alone strictly parses `cases.jsonl` (every line exactly one JSON object with one `"id"` that is a non-empty ASCII-digit string such as `"01"`): malformed lines, duplicate ids and an empty file fail (`malformed: <path> line N`, `duplicate: case NN`, `empty: <path>`). It scans every `.blood` file recursively under the unit root, skipping dot-directories and dot-files such as `.blood/` — matching `blood test` discovery; only real `test "case NN"` declarations count (comments, strings, char literals and raw strings are lexed so they do not fool it; `@skip` declarations may appear in coverage but fail `gate` via the skipped count) and duplicate test ids fail (`duplicate test: case NN`). It prints missing case ids and `coverage: X/Y cases`; it proves the case-id-to-test-name mapping, not that a test's assertions are meaningful. `diff-cases <old> <new>` parses both files with the same strict `parse_cases` as `coverage` first, then lists added, removed and changed ids and exits 1 if any differ. If either file fails strict parsing it prints the issues and `diff-cases: malformed cases file` to stderr, prints no `diff:` summary, and exits 1. |
| 7. Build | `blood build` (release: `blood build --release`), `blood run` | Compile the package to its binary and run it. The example builds `hello` and prints `total=10 page=2 per_page=3 -> start=3 end=6 pages=4`. |
| 8. Bench | `blood bench` (`-k SUBSTR`, `--compare REF`), `blood profile` | Time Blood benchmarks and compare a port against a reference before claiming it is faster. |

Blood's own reference for the rest: `blood guide [topic]` (offline cards: overview, `std`, `language`,
`effects`, `testing`, `perf`, `packages`, `traps`), `blood show --docs <sym>`, `blood pkg add <name>`
for a package that already does the job, `blood run` to run without a separate build, and
`blood --help` for everything else. Which unit goes first: one small, hot, self-contained function or
CLI module you can exercise on its own — `blood map --outline` shows the shape the port should have.

### What a recorded case is

A case is one call to the original with fixed arguments and the answer it gave:

```json
{"id":"04","fn":"page_window","args":[10,9,3],"ok":{"start":10,"end":10,"pages":4},"note":"page past the end clamps"}
{"id":"05","fn":"page_window","args":[10,0,3],"error":"RangeError: page must be >= 1","note":"page below one throws"}
```

`ok` is compared by value. `error` is compared as the original's error name and message text,
so the port has to reproduce those words on that input (in Blood that means a `fails` error
whose `message()` returns them). The example does exactly this.

`cases.jsonl` is written by the recording script and is the ground truth for the port. Inputs
you did not record are not checked, and the port may differ on them. Write down the inputs you
could not represent (the example's `TASK.md` notes that values beyond `u64` are not recorded)
rather than pretending the recording is complete.

## Never loosen a verdict

The loop only means something if a failure stays a failure until it is understood.

- **Do not edit `cases.jsonl` by hand.** To add a case, add its input to the recording script
  and run it again. If the script produced a wrong answer, fix the script's input list, not the
  line it wrote.
- **Do not delete, rename, skip or weaken a test to get green.** Tests are named after case
  ids so a missing test is visible. `blood test` also accepts choice flags (`-k`, seeds,
  engines); use them to diagnose, not to hide a failure from the final run.
- **Do not edit `original/` while porting.** If the original has a bug you mean to fix, that is
  a behavior change: say so, change the original, re-record, and show which cases changed.
- **The verdict is Blood's output, not the agent's claim.** Run `blood test`, `blood check`
  and `blood lint` and quote them. If one was not run, say so.
- **Widening an error to make a test pass is a decision to report.** If the port fails with a
  different error or message than the recording, either the port is wrong or the recorded
  behavior is wrong. Pick one and say which.

## What it can't catch

- Inputs outside the recording. A passing run proves those cases, not every case.
- Behavior the original gets from its environment (clock, randomness, files, network, locale).
  Make those parameters of the unit so the recording can fix them, or leave the unit where it
  is and treat it as a known gap.
- Performance. Correctness first; measure separately with `blood profile` and `blood bench`.
- Value-level numeric mismatches hidden by type choice: choosing `u64` in the port after
  recording only non-negative integers proves nothing about negative or fractional inputs.

## Whole apps and new apps

[`skills/everything-bleeds/whole-app.md`](../skills/everything-bleeds/whole-app.md) covers
porting a larger program unit by unit: keep the original runnable, write one task and one
recording per unit, port and verify each, and only then switch the entry point. There is no
shadow proxy, traffic capture or front-door tool for the app you are porting; the check is the
recorded cases and Blood's own commands. For a program that starts in Blood instead of replacing one,
see [`new-app.md`](../skills/everything-bleeds/new-app.md). Language notes for TypeScript/JavaScript,
Python, Rust and Go are in [`languages/`](../skills/everything-bleeds/languages/).

## Is a port worth it?

There is no `worth-it` command in this repository. What Blood gives you is its own profiler and
benchmarker; use them before deciding.

- If your program is mostly waiting (network, disk, child processes), a port does not shorten the
  wait. Keep the original.
- If the hot path is a tight loop over strings, bytes or numbers, Blood has a real chance to be
  faster. Port that unit, and `blood bench` tells you whether it is.
- If you only want a faster program and the original is already fast enough, keep the original.
- Blood is pre-1.0 and its package ecosystem is young. A port is a maintenance commitment written
  in a language that still changes.

Two reasons to port without speed at all: you want one static binary with no runtime on the target
machine, or you want the behavior you care about pinned by recorded cases from here on. Either way,
the check is the point.

## What runs and what it touches

Everything Bleeds is instructions and docs plus one small Blood CLI built from this repository. It
has no npm package, no MCP server, no telemetry and no account; it sends nothing anywhere. What
reaches the network is what you or your agent run: Blood itself (`blood pkg add`, `blood update`),
the installer when you fetch it, and your agent's own model. Recorded cases are real inputs and
outputs of the original, so read `cases.jsonl` before committing it or pasting it anywhere.

Recording runs the original program's real code. Work on a copy, use test data only, and do not
record against production credentials or databases. Blood is pre-alpha and its crypto and TLS
packages are unaudited — do not hold keys or terminate TLS with a port you cannot review.

## Working example

One example shows the whole loop without an agent. [`examples/hello`](../examples/hello) is the toy
unit: a Node original (`original/paginate.mjs`), its recording script, 12 cases, the Blood port, 12
tests, a `TASK.md` and a `package.blood`.

The walkthrough below uses `hello`.

```sh
git clone https://github.com/Luke-McElroy/everything-bleeds
cd everything-bleeds/examples/hello
node original/record.mjs   # writes cases.jsonl from original/paginate.mjs
blood test                 # 12 tests, one per recorded case
blood check && blood lint
blood build --release && ./hello
```

```text
ok listed=0 picked=12 executed=12 passed=12 failed=0 skipped=0 refused=0
ok: check
ok: 0 lint findings
ok: built hello.main -> hello
total=10 page=2 per_page=3 -> start=3 end=6 pages=4
```

With the checker built and on `PATH` ([Building the tool](install.md#building-the-tool)), the same
loop runs in two commands:

```sh
everything-bleeds record .   # runs original/record.mjs twice and compares
everything-bleeds gate .     # coverage + blood test + blood check + blood lint
```

```text
recorded: 12 cases
stable: yes
changed since previous: 0 added, 0 removed, 0 changed
coverage: 12/12 cases
ok: blood test
ok: blood check
ok: blood lint
gate: pass
```

`gate` prints `ok: blood <step>` for each passing step; a failing step prints its full captured
stdout and stderr in labelled blocks. `gate: pass` or `gate: fail` is its final line, and it exits
1 on any failure.

### Catch a mistake in the port

Delete the clamp on `start` in [`src/pages.blood`](../examples/hello/src/pages.blood):

```diff
-    let start = std.num.min((page - 1) * per_page, total)
+    let start = (page - 1) * per_page
```

```text
hello.pages.case 04: page past the end clamps (depth 0, Direct) native
  fail cases=1: blood failure: assert failed in hello:hello.pages.case 04: page past the end clamps (src/pages_tests.blood:19)

listed=0 picked=12 executed=12 passed=11 failed=1 skipped=0 refused=0
```

Case 04 recorded that a page past the last one clamps to `total` instead of failing. The unclamped
port is wrong, and `blood test` names the case. Put the line back and rerun; `passed=12` again.
That is the whole idea: the recording, not the agent's opinion, is the verdict.
[What the recording missed](#what-it-cant-catch) is written down next to the example, not hidden.

**What a pass means.** `blood test`, `blood check` and `blood lint` all pass, and every line of
`cases.jsonl` has a passing test named after its id. It means the port matches the original on the
inputs that were recorded. Inputs nobody recorded can still differ.

