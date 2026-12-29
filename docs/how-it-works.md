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
one command. Callers keep the original beside the port until you say cut over.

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
tested against recorded cases, and the worked example is a second recording.

| Path | What it is |
| --- | --- |
| `package.blood`, `src/main.blood` | The root Blood package: the `everything-bleeds` CLI — repository commands `sync` and `verify`, and unit checker commands `coverage`, `diff-cases`, `record` and `gate`. Build with `blood build -o everything-bleeds .`. |
| `tools/sync/` | The recording unit for the sync port: `original/` (the original shell behavior), `cases.jsonl` (ground truth for the sync port, never edited by hand), `TASK.md`. |
| [`skills/everything-bleeds/`](../skills/everything-bleeds) | The canonical skill: `SKILL.md`, `whole-app.md`, `new-app.md` and `languages/`. Edit here. |
| [`plugin/`](../plugin), [`directory/`](../directory) | Generated copies of the skill, written by `sync`. Do not edit by hand. |
| [`scripts/sync.sh`](../scripts/sync.sh) | Shim that calls the Blood tool, so existing habits keep working. |
| [`examples/hello/`](../examples/hello) | The worked port: Node `pageWindow` recorded into 12 cases (`examples/hello/cases.jsonl`, ground truth for `page_window`) and ported to Blood. |

`tools/sync/cases.jsonl` is the ground truth for the sync port and `examples/hello/cases.jsonl` is
the ground truth for the `page_window` port. Neither is edited by hand; changing either means
changing the recorder and re-recording.

## The loop

| Step | Command or tool | What it does |
| --- | --- | --- |
| 0. Profile | `blood profile <entry>` | Where a Blood build spends its time (`--lines`, `--callers`, `--alloc`, `--against CMD`). Use it to find hot code worth moving; code that is not hot is not worth porting. |
| 1. Read and plan | `blood map --outline`, `blood show --docs <sym>`, your editor | Read the original unit, list its entry points, inputs and failure modes, and pick one unit you can verify on its own. Write the task for the port (`TASK.md`, like the one in [examples/hello](../examples/hello/TASK.md)): unit, end state, recorded behavior, port files, done criteria, known gaps. |
| 2. Record | `everything-bleeds record <unit-dir>`, or a script you keep beside the original (`original/record.mjs` in the example) run with its runtime | Runs the original on a chosen list of inputs and writes one line per case to `cases.jsonl`: `{id, fn, args, ok}` or `{id, fn, args, error}`. Choose boundaries, empty and zero, one past the end, both-invalid ordering, and every branch. `everything-bleeds record` runs the recorder twice and prints `recorded: N cases` and `stable: yes` or `no`; without the tool, run it twice yourself: `node original/record.mjs`. |
| 3. Port | `src/<unit>.blood` | Write the Blood version. Give each public item `pub`, state effects with `needs` and `fails`, and keep the recorded error text reachable (the example's `PageError.message`). `blood guide language`, `blood guide effects` and `blood guide std` are offline references. |
| 3. Tests | `src/<unit>_tests.blood` | One test per recorded case, named after its case id (`test "case 04: ..."`). `blood test` runs sibling `*_tests.blood` files against the code they reach. |
| 4. Test | `blood test` | The main verification step. A fresh run over the example reports `picked=12 passed=12 failed=0`. A failure names the test and the source line. |
| 5. Check | `blood check` | Compiler and effect checks: types, `needs`/`fails`, ownership. |
| 6. Lint | `blood lint` (preview fixes with `blood lint --fix --dry-run`) | Style, naming and dead-code findings. |
| 6b. Gate | `everything-bleeds gate <unit-dir>` (falls back to `blood test`, `blood check`, `blood lint`) | One command for coverage, test, check and lint; exits 1 on any failure and ends with `gate: pass`. `coverage` alone prints missing case ids and `coverage: X/Y cases`. `diff-cases <old> <new>` lists added, removed and changed ids between recordings and exits 1 if any differ. |
| 7. Build | `blood build` (release: `blood build --release`), `blood run` | Compile the package to its binary and run it. The example builds `hello` and prints `total=10 page=2 per_page=3 -> start=3 end=6 pages=4`. |
| 8. Bench | `blood bench` (`-k SUBSTR`, `--compare REF`), `blood profile` | Time Blood benchmarks and compare a port against a reference before claiming it is faster. |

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

## Working example

[`examples/hello`](../examples/hello) is the whole loop without an agent: a Node original
(`original/paginate.mjs`), its recording script, 12 cases, the Blood port, 12 tests, a `TASK.md`
and a `package.blood`. `blood test`, `blood check`, `blood lint` and `blood build --release`
pass on it as committed, and removing one clamp in `src/pages.blood` makes case 04 fail — see
the [README](../README.md#try-it). With the checker built, `everything-bleeds gate .` in
`examples/hello` reports `coverage: 12/12 cases` and ends with `gate: pass`.
