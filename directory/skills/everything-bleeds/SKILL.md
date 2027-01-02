---
name: everything-bleeds
description: Port or migrate TypeScript/JavaScript, Python, Rust or Go code to Blood, from one hot function up to a whole app rewritten as a pure Blood app - profile, plan, record the original's behavior, port one unit at a time, test against the recorded cases, bench if the unit is hot and gate on blood test, check and lint. Also writes a new CLI app in Blood spec first, checked against cases the user approved. Use when asked to rewrite, port or migrate code or an app to Blood, to plan such a migration, to make slow code faster with Blood, or to build a new command-line tool in Blood.
---

# Everything bleeds into Blood

Port one unit at a time, even when the goal is the whole app. Record what the original does **before**
writing Blood, treat the recorded cases as the ground truth, and call a unit done only when its gate
passes: `blood test`, `blood check` and `blood lint` (or `everything-bleeds gate <unit-dir>`, which
runs those plus a one-test-per-case coverage check), with one passing test per recorded case.

**Honest scope of v1.** This skill is instructions and file conventions, plus one small checker
CLI, `everything-bleeds`, built from this repository (a Blood package at its root). The checker
works on the `cases.jsonl` convention this skill defines: `record <unit>` runs the original's
recorder twice and reports how many cases it wrote and whether they were stable (it supports
`original/record.mjs`, `record.py`, `record.go` and `record.sh` only; Rust recorders are run
manually — see [languages/rust.md](languages/rust.md)), `coverage <unit>`
lists recorded ids with no matching `case NN` test, `diff-cases <old> <new>` shows ids added,
removed or changed between two recordings, and `gate <unit>` runs coverage plus `blood test`,
`blood check` and `blood lint` in one command. It is optional: if the tool is not built or on
`PATH`, the same steps are plain scripts, files and `blood` commands you run yourself (both
fallbacks are given below). The checker is not a fuzzer, shadow proxy, MCP server or agent tool
server; recording the original, writing `cases.jsonl` and `TASK.md`, and approving cases are
still scripts and files you write and commit. Blood is **pre-alpha** (`blood guide`,
`blood --version`; no back-compat before 1.0, crypto and TLS packages unaudited): a compiler or
`std` gap is reported to the user, never hidden by weakening a case. If `blood` is not on `PATH`,
install Blood from its releases and check `blood --version`.

**Whole app to a pure Blood app** (the user wants the app rewritten in Blood, with the original kept
only as reference): read [whole-app.md](whole-app.md) first and follow it. It grills the user on the
decisions, researches the dependencies, records the whole app, puts a Blood front door in front of
the original, runs the steps below for every unit, then lifts the app to one pure Blood package.
CLIs and libraries are the supported paths in v1; HTTP servers need more harness work (whole-app.md).
Once the app is lifted and its replay passes, leave the check to whoever changes the port next,
person or agent: put this first in `blood/DECISIONS.md`, and tell the user it is there.

```markdown
## How to check a change
After any change to `blood/` or to the original, run the gate for the unit you touched from its
directory: `everything-bleeds gate <unit-dir>` (built at the repository root, `./everything-bleeds
gate <unit-dir>`). It checks that every `cases.jsonl` id has a `case NN` test, then runs `blood
test`, `blood check` and `blood lint`. For a directory with no `cases.jsonl` (the app package, or
the repository root), add `--allow-no-cases`: `everything-bleeds gate --allow-no-cases <dir>`.
Also run `blood/app-cases/replay.sh -- <pure build>` for the app's recorded runs. Without the
checker, `blood test`, `blood check` and `blood lint` are the same gate. The change is done when
it passes.
```

**When nobody can answer** (a headless or background run, or the user said so): keep every check,
and take your recommended answer wherever a step waits for the user; do not stop and do not skip
the record or gate steps. Record the original before you write any Blood. Write each assumption
to `blood/DECISIONS.md` as `Status: assumed` and list them at the end of the run. For a whole app
run `blood/app-cases/replay.sh` and `everything-bleeds gate` as [whole-app.md](whole-app.md) says.
Whatever loosens a check stays with the user: leave it red and report it.

**A new app in Blood** (nothing to port: the user wants a new command-line tool): read
[new-app.md](new-app.md) and follow it. The user's approved cases stand in for the original.

**Before writing a port, read the file for the unit's source language** in [languages/](languages/):
how its constructs map to Blood, how to record it, and the traps that made recorded cases differ.
[typescript.md](languages/typescript.md) (TS and JS), [python.md](languages/python.md),
[rust.md](languages/rust.md), [go.md](languages/go.md). Other source languages have no trap list in
v1: use the general loop and say the trap coverage is thin.

## The loop

```text
0. profile (speed goal only)   which unit is hot, and is a port worth it
1. analyze, then stop          plan in the source language; user approves first unit + end state
2. record, then port           original/record.<ext> -> cases.jsonl + TASK.md; port src/<unit>.blood
                               (everything-bleeds record <unit> runs the recorder)
3. check                       blood test (one test per case id); bench if hot; gate =
                               blood test + blood check + blood lint (+ blood build)
                               (everything-bleeds gate <unit> runs coverage + the three verbs)
4. cut over                    the user's call; the original stays as reference until they say so
```

A **unit is done** when its gate passes, every line of `cases.jsonl` has a passing test named after
its case `id`, and the port computes every answer instead of replaying recorded ones. A **whole app
is done** when every unit is in Blood, `blood test`/`check`/`lint` pass for the app and every unit,
and the app runs with no fallback to the original (whole-app.md step 6).

## 0. Profile: find what is worth moving (speed goal only)

If the user wants speed, measure before choosing. Profile the original with its runtime's own
profiler on a real workload, as its language file says (`node --cpu-prof`, `python3 -m cProfile`,
`go test -bench . -cpuprofile`, `perf` for Rust). Record the workload, machine and numbers; they are
the baseline in your report.

- A small function called once per item is **not** worth porting alone: a call from the original
  runtime into a Blood executable costs more than the work, and JITs run tiny functions in
  nanoseconds. Port the loop, the command or the whole executable so the hot path runs in Blood.
- Code that is already compiled (numba `@njit`, Cython, wasm) gains little. Say so before porting.
- If the user only wants a migration, skip to step 1.

## 1. Plan, then stop

Read the original like a planner: entry points, the units with their callers, and every dependency
mapped to Blood: `std` first, then a package from `blood pkg add <name>` (`blood guide packages`,
`blood map --sig` on the package). Do not hand-roll what `std` or a package already does, and flag
each dependency with no Blood equivalent: those are the plan's biggest risks. Present a short plan
(units in order, dependencies first; what stays out of scope; risks) and ask the user, before
writing any code:

- which unit goes first, and
- that unit's **end state**:
  - `cli`: the port ships as a Blood executable (`blood build --release`); the original stays as
    reference until the user cuts over.
  - `lib`: the port ships as a Blood package or module that other Blood code imports.
  - `scaffold`: a unit inside a whole-app port, wired into the front door now and lifted later
    (see [whole-app.md](whole-app.md)).

**Wait for the user's approval of the plan, the first unit and its end state.**

## 2. Record, then port one unit

### 2a. Record the original: the ground truth

You write the recorder, and it is the only thing that writes `cases.jsonl`. To run it, prefer the
checker when the tool built from this repository is on `PATH`: `everything-bleeds record <unit-dir>`
runs `original/record.mjs`, `original/record.py`, `original/record.go` or `original/record.sh`
(in that order; those four extensions only) twice, prints the case count and whether both runs
matched, and exits 1 if the recorder fails or the two runs differ. **Rust recorders are not
supported by `everything-bleeds record`** (`original/record.rs` is never found): run the Rust
recorder twice yourself with `cargo run --example record` and compare the two `cases.jsonl`
outputs, as [languages/rust.md](languages/rust.md) says. Without the tool, run the recorder with
the source language's runtime yourself (below). A unit directory mirrors
[examples/hello/](https://github.com/Luke-McElroy/everything-bleeds/tree/main/examples/hello):

```text
<unit-dir>/
  original/<unit>.<ext>     the original unit (copied, or imported in place): reference, read-only
  original/record.<ext>     the recorder: inputs -> calls -> writes ../cases.jsonl
  cases.jsonl               recorded behavior, one JSON object per case; never edited by hand
  TASK.md                   the unit, end state, files, done-when, notes and gaps
  package.blood             Package { name: "<unit>" ... }   (`blood new <dir> --name <unit>`)
  src/<unit>.blood          the port
  src/<unit>_tests.blood    one test per recorded case, named "case NN: note"
```

What to record:

- Inputs from the user's examples and tests, then the edges: zero and empty, negative, bounds
  (`i64`/`u64` limits), non-ASCII (`İstanbul`, `straße`, emoji), two invalid arguments at once (to
  see which error wins), missing and malformed input, structured arguments. One behavior per case.
- Each case is one line: `{"id":"05","fn":"page_window","args":[10,0,3],"error":"RangeError: page must be >= 1","note":"page below one throws"}`
  or the same with `"ok": <result>` when the original succeeds. `error` is the exact text the
  original hands a caller, in the convention the language file fixes (`<ErrorName>: <message>` for
  JS and Python; the returned error's own text where the language returns errors). `note` says what
  the case pins down.
- IDs are stable ("01", "02", ...). Never renumber or delete an existing id without the user's
  approval: that changes the recording. Adding a case means adding its input to the recorder and
  running it again.
- Run the recorder with `everything-bleeds record <unit-dir>` (recorders named `record.mjs`,
  `record.py`, `record.go` or `record.sh` only), or without the tool with the source language's
  runtime (`node original/record.mjs`, `python3 original/record.py`,
  `go run original/record.go`). For Rust, `everything-bleeds record` does not apply: run
  `cargo run --example record` twice yourself and compare the two `cases.jsonl` files
  ([languages/rust.md](languages/rust.md)). Either way it runs twice and the two
  runs are compared: an input whose original answer is not stable (clock, randomness, hash order)
  is not a case until the recorder pins it (fixed clock, fixed seed) or drops it. With the tool,
  a `record: unstable recording` message (and exit 1, with the previous `cases.jsonl` restored)
  means the two runs wrote different `cases.jsonl`; fix the recorder before
  porting. To see what changed after re-recording, `everything-bleeds diff-cases <old> <new>`
  lists added, removed and changed ids and exits 1 if any changed (or if either file fails
  strict parsing).
- Made-up values only, addresses at `example.com`. Never record real secrets or personal data.
- If the original has tests, their inputs are your starting cases; the recorder becomes the
  characterization suite. Commit the recorder and `cases.jsonl`.

Write `TASK.md` beside them: unit and source file, end state, the recorded cases and the recorder
that writes them, the port paths, and **Done when**: `blood test`, `blood check` and `blood lint`
pass, and every line of `cases.jsonl` has a passing test named after its `id`. Under `## Notes`,
record what the recording revealed (order of checks, clamping, exact error text) and the open gaps:
inputs the port cannot represent, behavior no case reaches. TASK.md points at files; it does not
copy them.

### 2b. Port it

Read the language file for the source language first, then `TASK.md` and the original at the lines
the cases touch. Write the port in `src/<unit>.blood` and its tests in `src/<unit>_tests.blood`
only; never edit `cases.jsonl` to match the port.

Blood idioms to write (see `blood guide` and the Blood skill beside this one):

| Write | Not |
|---|---|
| `pub` on exported items and fields; `priv` on helpers | bare new items |
| `@derive(Copy, Eq, Show)` for plain data | hand-written equality |
| `let i: u64 = 0`; `i += 1` | `let mut` |
| `loop (i: u64 = 0) { ... continue(i + 1) }` | `recur(..)` |
| `s.len()`, `v.len()`, `m.len()` | `s.len` |
| `std.sys.Stdio.write_out(s)?` inside `provide { std.sys.Host }` | `std.os.print` |
| `pub fn main() -> u8` for the exit status | `std.os.exit(1)` |
| `.Some(x)`, `.None`, `.Ok(x)`, `.Err(e)` | `Option.Some { value: x }` |
| `f() ?? v`, `f() catch { E { .. } => v }` | a blanket `catch { _ => () }` |
| `fn f(x: T) -> U needs { S } fails { E }` (`needs`/`fails` after `-> U`) | them before `->` |
| `if x is .Some(v)`, `let .Some(v) = x else { ... }` | a two-arm `match` to get a bool |
| `x.to_u64()`, `"hi $name (${u.age + 1})"`, `s.push(t)` | `as`, `"$u.age"`, `+` on `str` |
| `std.u64.MAX`, `fail .BadInput` | `u64::MAX`, `fail MyError.BadInput` |
| `for i in 0..n`, `1..=n`; `match` guards `x if ...` | C-style `for`, typed binders |
| `xs.filter { x => x.ok }`, `A -> B`, `ensures { r => r > 0 }` | `\|x\|`, `\|A\| -> B` |
| `//` and `///` comments; one statement per line; empty block `{}` | `/* */`, semicolons, two statements per line |
| `get_view`/`get_cloned`/`lookup` where absence is normal | a silent default from `?? 0` |

- **Errors keep the original's words.** Return the original's error as your own error type
  (`pub enum PageError { ... }` with `fails { PageError }`), and let a `PageError.message(e) -> str`
  return the exact recorded text, word for word, same quoting and numbers. Never reword an error.
  Never replace it on its way out with a catch-all. If the original throws, the port fails; it
  never traps. A trap (bad index with `[i]`, `.get` … `?`) where the original throws a catchable
  error fails the gate.
- **No silent defaults.** For each value, port its conversions, truthiness, equality, ordering and
  iteration from the original's definition. Do not write `?? 0`, a default derive or a plausible
  fallback where the original would fail or return something else: it passes every case until one
  reaches it.
- **Order.** `Map` keeps insertion order until `.remove`; use `std.OrderedMap` where order must
  survive removal (`std.OrderedMap` is not prelude). `Map`, `Set` and `OrderedMap` are unseeded:
  use `std.SecureMap` for untrusted keys.
- **Regex and text.** If the original uses a regex engine Blood's packages do not match
  (`std`/`pkg regex`), record real text the pattern sees; `\w`, `\d`, `\b` and case-folding treat
  non-ASCII differently from JS/Python/Go. Say so when reporting.
- **Already exists.** Check `blood map --sig 'std.*<name>*'` and `blood pkg add <name>` (and
  `blood guide packages`) before writing a helper. If a package covers it, use the package; if one
  needs a `Grant`, add it as printed. Do not copy the original's hand-rolled routine if `std` has
  the same thing with the same behavior. If `std`'s routine differs, say so and match the original.
- **Size.** The port is expected to stay near three times the original's lines plus 50 for types
  and imports. Over that: use existing packages or fold repeated code. If matching behavior needs
  more (a parser no package reproduces), tell the user rather than dropping behavior.
- **No FFI by default.** `@ptr` FFI is for a behavior no Blood package can produce: keep it
  minimal, isolated and commented with why, and tell the user. `dbg(expr)` is for debugging and
  goes before the gate.
- **Tests.** `src/<unit>_tests.blood` gets one `test "case NN: <note>"` per recorded case, named
  after its id, comparing the `ok` value or the exact `error` text. Add tests for logic you reason
  about; the cases are what the port is compared with.
- **When the user corrects a behavior**, write the rule into `TASK.md` under `## Rules` (or
  `blood/RULES.md` in a whole-app port) and add a case for it. A rule is not done until a case
  checks it.

## 3. Check it

```sh
cd <unit-dir>
blood test                        # inner loop: one test per recorded case
everything-bleeds gate .          # gate: coverage + blood test + blood check + blood lint
blood check                       # gate (when not using the checker)
blood lint                        # gate (when not using the checker)
blood build -o <out>              # end state cli: gate
blood bench -k <unit>             # speed goal: the port on its own
blood profile <entry> --alloc     # where a slow port spends its time
```

`everything-bleeds gate <unit-dir>` is the one-command gate when the checker tool is built and on
`PATH`: it checks that every `cases.jsonl` id has a `case NN` test (`coverage: X/Y cases`), then
runs `blood test`, `blood check` and `blood lint`, and exits 1 on any failure. It does not build:
run `blood build` yourself for a `cli` end state. `everything-bleeds coverage <unit-dir>` alone
prints the missing ids and `coverage: X/Y cases`, exiting 1 if any recorded id has no test.

- Inner loop: edit, run `blood test` (skip `check` and `lint` until the end; checks what the
  selected tests reach). `blood test` exits `2` on zero matches: a run that selected no test is a
  failure, not a pass. Run `blood check` and `blood lint` once at the end.
- A failing case means the port is wrong: fix the port. Never change `cases.jsonl`, a test's
  expected value, or a flag that rewrites expectations to turn a red test green.
- **Stalled:** if three changes to `src/<unit>.blood` in a row pass no new case, stop editing. Show
  the user the failing cases and ask; they may know the rule you are missing.
- **Speed goal:** time the original on the baseline workload and the port with `blood bench` (or
  `blood profile` for a whole entry) on the same inputs, same machine, more than once. Include the
  cost of starting the executable. Report numbers as measured on this machine. Do not claim a
  speedup you did not measure, and do not ship a port that makes callers slower without saying so.
- **Gate** (once the inner loop is green): `everything-bleeds gate <unit-dir>` (coverage +
  `blood test` + `blood check` + `blood lint`), plus `blood build` for a `cli` end state; without
  the checker tool, run `blood test` + `blood check` + `blood lint` and check coverage yourself
  (every `cases.jsonl` id has a `case NN` test) so the verdict is the same. `check` must pass with
  no errors; `lint` with no warnings (`blood lint --fix` is fine for style, never to change
  behavior); every recorded case passes; every export is `pub` and named for the caller; no
  `todo!`/`unimplemented!`; no FFI without its reason. Report the exact commands you ran and their
  result.
- **Review before done.** Before you call a unit done, have a fresh agent that has not seen your
  reasoning review the original, `src/<unit>.blood`, the rules and the test output, and ask what
  the port does differently from the original that no case checks:
  silent defaults, reworded errors, hand-written copies of routines the original took from its
  standard library, inputs no case covers. Turn each finding into a case (add it to the recorder)
  or a fix, never into a comment.

## 3b. Find new cases: a separate lane

Fixing and finding are two lanes. While fixing, work only on the failing cases. Finding is its own
step after tests pass, or another agent's job: add inputs to the recorder, run it
(`everything-bleeds record <unit-dir>`), and diff `cases.jsonl` (`everything-bleeds diff-cases
<old> <new>` or `diff` on the saved copy); every new case goes back to the fixing lane. An input added by hand becomes a case
only when the original answers it the same way twice and the port differs. Aim at the gaps `TASK.md`
lists: bad input, bounds, unicode, structured arguments. No fuzzer ships in v1; if you want one,
write it into the recorder (inputs drawn from a fixed seed, re-runnable) so new cases are
reproducible. Say how many cases came from where when you report.

## 4. Ship it safely

Cutover is the user's decision. For a `cli` end state, `blood build --release` produces the
executable; tell the user the exact command and path, and leave the original in place until they say
to cut over. Run the port beside the original and compare outputs before asking for cutover. There
is no shadow drop-in in v1: if the user wants shadow traffic for a server, write the proxy harness
yourself or use whole-app.md's replay harness. A `lib` end state is cut over when its Blood package
is what the callers import; ask first.

## 5. Done means gate passes

A unit is done only when gate passes and every `cases.jsonl` line has a passing test named after its
`id`. **Never loosen a verdict to turn it green:** no editing `cases.jsonl`, no weakening a test's
expected value, no skipping or deleting a failing case, no `blood lint` waiver to hide behavior.
If a check is wrong, tell the user; the decision to accept a difference is theirs, and it belongs
in `TASK.md` with its reason. If the original changed after recording (a file or dependency moved),
record again and port the difference; do not change the port to follow an unrecorded answer.

**Say what was tested, not more.** Report the gate commands and their results, which cases ran and
passed, and which paths no case reaches (still unknown). A pass covers the recorded calls only.
Name anything that could not be checked (timing, a network service, inputs Blood cannot represent
such as integers beyond `u64`). Report gaps, not a way around them.

Then report to the user, and **wait for their go-ahead before the next unit**:

- what changed (files, functions, recorded case count),
- gate results (`everything-bleeds gate <unit-dir>`, or `blood test`, `blood check`, `blood lint`
  run directly) and any `bench` numbers,
- behavior differences, gaps and risks left,
- what is left in the plan.

## When Blood gets in the way

A port can expose a gap or bug in Blood itself (`std`, a package, a diagnostic that looks wrong).
Keep the failing case, do not edit the recording, reduce it to a small reproduction, and report it
to the user. Do not change the port's behavior to what the compiler gets wrong; leave that unit in
the original or wait for the fix. Read `blood guide` and `blood show --docs <symbol>` before guessing
an API, and consult the Blood skill's references for diagnostics.

## What v1 does not do

- The checker CLI covers `record`, `coverage`, `diff-cases` and `gate` for the `cases.jsonl`
  convention only. It is not a fuzzer, not a shadow proxy, not an MCP or agent tool server, and it
  does not write recorders, cases, `TASK.md` or ports for you: those are files and scripts you
  write and commit. No automatic bridge from the original's runtime into Blood.
- No `bench` comparison against the original: time the original with its runtime and the port with
  `blood bench`/`blood profile`, and say what was measured. The checker does not time or compare
  benchmarks.
- No app-level record/replay commands: [whole-app.md](whole-app.md) defines `record.sh`/`replay.sh`
  harnesses you write.
- Language trap files exist for TypeScript/JavaScript, Python, Rust and Go only.
- HTTP servers are possible in Blood (`pkg/http`) but v1 supports CLI and library whole-app ports
  best; a server's recording and shadow harness is extra work you write and report.
