# Whole app to a pure Blood app

The goal: a standalone Blood package that does what the original app does, with the original kept
only as reference. The app stays runnable at every step: a Blood **front door** owns the entry point
early and hands whatever is not ported yet to the original, units move into Blood one at a time
through steps 1 to 5 of [SKILL.md](SKILL.md), and the **lift** at the end removes the fallback. The
user makes the decisions; you find the facts.

Everything you write for the port lives in `<repo>/blood/`: `MAP.md`, `DECISIONS.md`,
`GLOSSARY.md`, `HANDOFF.md`, `RULES.md`, `research/`, `app-cases/`, the unit directories
(`blood/<unit>/`, one per unit: `original/`, `cases.jsonl`, `TASK.md`, `package.blood`, `src/`) and
the `app/` package.

**Honest scope of v1.** No command records or replays an app for you: `record.sh` and `replay.sh`
in `blood/app-cases/` are scripts you write and commit. There is no generated port map, no shadow
proxy, no obligation registry. Blood is pre-alpha; a compiler or `std` gap is reported, not hidden.
CLIs and libraries are the supported paths; a server follows the same steps with more harness work
you write and report.

## The map

A whole-app port outlasts one session, so `blood/MAP.md` carries it between sessions: the goal, an
index of the ADRs in `DECISIONS.md`, every unit of the plan with its state (`open`, `claimed by
<session> <date and time>`, `done`), the **coverage list** (each command, flag, environment
variable or route the original offers, and the case id that exercises it, or `uncovered`), open
questions, and what is out of scope. Write it after the grilling and keep it current; it points to
the other files and never copies them.

A session **claims** one unit in the map before it starts, ports that unit, and marks it `done`
with its gate result and case counts. A claim names the cases it means to close and the paths it
will change (`blood/<unit>/`, `blood/app/src/units/<unit>.blood`). Before editing, read the other
claims and pick a unit whose paths do not overlap; a claimed unit belongs to its session. A claim
informs and never locks: renew its time at each checkpoint, and a claim not renewed for two hours
has lapsed, so another session may take the unit and says so in the map. A new session starts by
reading `MAP.md`, then `HANDOFF.md` when there is one.

There is no generated port map in v1: check `MAP.md`'s claims about what exists against
`blood map blood/<unit>` (signatures, files) and against fresh gate and replay output. A gate that
"passed in the log" was not checked on this machine: run it before you rely on it.

## 1. Grill the user

Interview the user until every decision the port depends on is settled. Map them as a **design
tree**: each decision branches into the ones that hang off it. Ask in **rounds**: a round is the
whole **frontier**, every decision whose prerequisites are already settled. Number each question,
give your recommended answer, and word it so "yes" accepts the recommendation:

```text
❓ **Q1** - **<title>**: <question, with the choices>

➡️ <recommended answer>
```

Wait for the answers, recompute the frontier, ask the next round. A question that depends on
another open question waits for a later round.

Facts are yours to find, never the user's: read the code, `blood map` the original's structure,
list dependencies and for each one check `std` and `blood pkg add`/`blood guide packages`, and send
subagents for the rest. Blood's own fit is part of the facts: it builds for **macOS 15+ arm64,
Linux x86-64-v3 and Linux arm64** (Clang 16+ needed to build), and a target outside that list is a
scope question for the round, early.

Seed branches (the tree grows from the answers):

- **Shape**: CLI, HTTP server, worker, library, or desktop/UI. Which entry points. (UI code usually
  stays outside Blood; decide what replaces it or that it stays.)
- **Scope**: every feature, or drop dead and deprecated ones. What stays in the original language
  for good, and why.
- **Equivalence bar**: byte-for-byte output, or equal after normalizing (key order, float
  formatting, whitespace, error text). Exit codes, error messages, log lines. For numeric code, a
  float tolerance, or the same state after N steps.
- **Compatibility**: config files, environment variables, on-disk and wire formats, CLI flags,
  HTTP routes and status codes that must stay the same.
- **Dependencies**: a Blood `std` function or package for every external dependency; async/task
  model, HTTP layer (`pkg/http`), database packages. Name every dependency with no equivalent.
- **Targets**: platforms, packaging, executable size or speed goals. Any target Blood does not
  build for is decided here.
- **Checkpoints**: when you stop for the user's go-ahead (default: after each wave of the plan).
- **Cutover**: switch at once, or run the Blood app beside the original first.

Done when the frontier is empty and the user confirms you share one understanding (when nobody can
answer, [SKILL.md](SKILL.md) says how to go on). Write every decision to `blood/DECISIONS.md` as a
short ADR, one section each, numbered in order and never renumbered; it is the source of truth for
the rest of the port:

```text
## ADR-007: Keep the config file format
Status: accepted (2026-11-16)   (later: superseded by ADR-012)
Context: <the facts that forced the choice>
Decision: <what we do>
Consequences: <what it rules in and out>
```

A changed decision gets a new ADR that supersedes the old one. Start `blood/GLOSSARY.md` beside it:
each of the original's domain terms, its meaning, and its name in Blood (type, module, function),
so every unit names the same thing the same way. Add to it as units bring new terms.

## 2. Research, in the background

For each dependency and framework decision, and each risk the plan flags as high, send a background
subagent to research it against **primary sources** only: the source library's own docs and code,
the Blood package's docs and code (`blood show --docs <symbol>`, `blood map --sig <glob>`,
`blood guide`), and language specs. Each writes one file, `blood/research/<topic>.md`, citing the
source of every claim and listing the semantic traps it found (rounding, sort stability, regex
flavor, unicode, integer width, error text, time zones).

Keep working while they read: only units that depend on a pending topic wait for it. Read a
topic's file before porting any unit it covers.

## 3. Record the whole app

Capture what the app does from the outside, so every later build is held to it:

- **CLI**: arguments, stdin and environment in; stdout, stderr, exit code and files written out.
- **HTTP server**: requests in; status, headers that matter and bodies out. v1 has no server
  recorder: write the request list and a replay harness yourself, and say that is what you did.
- **Library**: there is no process to replay, so skip app-level recording; each unit's recorder and
  `cases.jsonl` (SKILL.md step 2a) are the proof, and the public API's names and signatures are the
  contract.

Write two committed scripts in `blood/app-cases/`:

```text
blood/app-cases/
  cases.jsonl     one line per run: {"id","args","stdin","env","files_in","expect":{"status","stdout","stderr","files_out"}}
  record.sh       runs the original on every input and writes cases.jsonl and files_in/
  replay.sh       runs any build on every case, compares expect, reports each diff; exit 1 on any mismatch
```

- `record.sh` runs the original with each input (from the app's examples, tests and real
  workloads, plus the traps below) and records what came out. `replay.sh -- <command>` runs any
  executable on the same cases, so the original, the front door and the pure build are held to one
  bar; `replay.sh -- <command> <case-id>` reruns one case.
- **Traps**: non-ASCII and emoji strings, negative division and modulo (JS, Python, Rust and Go
  disagree), integer overflow, large and tiny floats, map and set order, regex lookaround, missing
  and malformed input, a file that cannot be written.
- **Run the original twice on every case.** Where its own runs disagree, the difference is
  **noise**: values that change (timestamps, ids), the same lines in another order (hash maps,
  concurrency), or a different number of lines. Ask the user about each one (is the order part of
  the contract? should output be sorted?), and fix the noise at the source in `record.sh` where you
  can: fixed clock and seed, fixed `TZ` and `LC_ALL`, a sorted output where the original already
  sorts or the user says order is free. Never accept noise silently, and never normalize noise in
  the port: normalize it in the recording, or record the decision in `DECISIONS.md`.
- **Paths and fresh state**: run each case in a clean temporary directory seeded from `files_in`,
  with the same directory name every time, so paths in output are stable. If an error names a
  machine path, make the harness use the fixed path or ask the user how to record it.
- **Verify the original passes 100% of cases** through `replay.sh` before writing the front door.
- **Coverage list**: list every command, flag, environment variable and route the original offers,
  mark the case id that exercises each, and list `uncovered` ones in `MAP.md`. Uncovered behavior
  is unknown, not done: every entry is either given a case or presented to the user, who decides
  what to cover and what is accepted as uncovered (recorded in `DECISIONS.md`). No obligation
  registry ships in v1; this list in the map is it.

## 4. Build the front door

Create `blood/app` (`blood new blood/app --name <app>`). It owns the entry point from now on: the
argument parser, config loading and setup from `DECISIONS.md`. Everything it cannot handle yet
falls back to the original:

- **CLI**: run the original with the same arguments, stdin and environment, and pass its stdout,
  stderr and exit code through. Read the exact process API first (`blood show --docs std.sys.Process`,
  `blood guide effects` for the `Host` needs); pass arguments through without shell re-quoting where
  the process API allows it.
- **HTTP server**: proxy every route not ported yet to the original server.
- **Library**: a Blood package with the public API; the original package keeps its callers until
  cutover.

`replay.sh -- <front door>` must pass 100% of cases before any unit moves. Count the **fallback
rate**: the share of cases (for a library, of public exports) the original still answers. It only
goes down; put it in `MAP.md` at each checkpoint. The code in `blood/app` is yours once created:
never regenerate over it.

## 5. Port every unit

Follow the plan's waves, lowest first, so every unit's dependencies are already in Blood; take a
tangled core in one large piece rather than writing glue around it. Claim the unit in `MAP.md`, and
read `blood/RULES.md` first: it holds every behavior the user has corrected so far, and the port
keeps each one. When the user corrects behavior, add it to `blood/RULES.md` before going on. Each
unit gets a directory `blood/<unit>/` with the layout from SKILL.md step 2a, and goes through steps
1 to 5 of SKILL.md with end state `scaffold`. Then:

1. **Wire the unit into the front door**: write the glue in
   `blood/app/src/units/<unit>.blood` (namespace `<app>.units.<unit>`): read the arguments or the
   request, call the unit package's `pub` function, answer what the original answers (stdout and
   exit code, or status, headers and body). Then make the front door route the commands or routes
   the unit covers to the glue instead of the fallback. A CLI unit is reached through whole
   commands only: for a unit of helpers (an escaping function, a parser), wire the commands that
   call them and write those commands' Blood code in the glue. A command name that matches no unit
   (no arguments at all, an unknown command) is the front door's own fallback. For a library,
   `blood/app/src/units/<unit>.blood` re-exports the unit's `pub` API and the original package is
   pointed at the Blood package.
2. **Replay**: 100% again after each unit, and a lower fallback rate.
3. **Keep the kill switch**: the glue reads `EVERYTHING_BLEEDS_UNIT_<NAME>` from the environment
   (`std.sys.Env.var`); `original` sends that unit back to the fallback until the lift. Test it
   once and write it in `MAP.md`.

When `replay.sh` goes red, fix one case at a time: run that case alone
(`replay.sh -- <build> <case-id>`), read its diff, form one hypothesis, change the port, rerun the
case until it is green, then run the full replay so the fix broke nothing else. A failing case is a
bug in the port, never in the cases: never edit `cases.jsonl` or a recorded expectation to pass.

Units in one wave do not depend on each other, so a wave can go **in parallel**: you coordinate,
and give each unit to its own subagent with the unit id, the `MAP.md` claim, and the files to read
(`DECISIONS.md`, `GLOSSARY.md`, the unit's research, the language file, `blood/RULES.md`). Each runs
steps 1 to 5 of SKILL.md and returns its gate and case results. Before wiring a unit, have a fresh
agent (a different model when you can) review its port against the original, as SKILL.md step 3
says; then wire the units one at a time and replay after each. Keep fixing and finding apart: the
subagents close the failing cases, and a separate pass adds inputs to the recorders and `record.sh`
for new ones. Turn every mistake a subagent made into a rule for the next: an ADR, a glossary
entry, a case, or a line in `blood/RULES.md`.

Translate faithfully first, with the original's structure, types and error paths; make it idiomatic
only after replay passes, and run replay again. Where the original returns or throws an error,
return an error: traps (`[i]` on a bad index, a missing `.get` found by `?`) are for states the
original also treats as impossible, marked `// INFALLIBLE: <why>`. Errors carry the original's
words, as SKILL.md step 2b says.

Stop at the checkpoints from `DECISIONS.md`, and report the units done, gate results, replay
results, the fallback rate, uncovered entries from the coverage list, and what is left. At each
checkpoint, update `MAP.md` and write `blood/HANDOFF.md` for a fresh session: where the port stands
(fallback rate, the wave, the next unit), what is in progress or broken, and links to `MAP.md`, the
ADRs that matter now and the last replay report, plus the skill to load next (this one). Point to
files; copy nothing from them.

## 6. Lift to a pure Blood app

When the fallback rate is zero, every unit's gate passes, every recorded case replays against the
front door, and the coverage list is settled with the user (each entry covered, or accepted as
uncovered in `DECISIONS.md`), do the lift on a copy first:

1. Delete the fallback path and the kill switches.
2. Make `blood/app` call the unit code directly: each unit's `src/<unit>.blood` becomes a module
   or a package dependency of `blood/app` as `blood guide packages` describes, with no glue left
   that shells out.
3. Work the lift checklist: every target in `DECISIONS.md` built or checked where it is installed;
   assets read at run time or embedded (act on what the build warns about); `blood check`,
   `blood lint` and `blood test` pass on the app and on every unit; `replay.sh -- <pure build>`
   passes 100%; `blood build --release` succeeds. For a library, turn the public-API checks that ran
   through the original callers into Blood tests against the package.
4. Only when everything passes are the changes written back; a failure leaves the tree as it was
   and names the copy to look at. Fix each warning and each skipped target (packaging is yours,
   with the user), then report them.

Once the lift passes, leave the check to whoever changes the port next, person or agent: put the
`## How to check a change` block from [SKILL.md](SKILL.md) first in `blood/DECISIONS.md` (exact
gate commands for the units, the app package and replay), and tell the user it is there.

## 7. Prove the app, then cut over

`replay.sh -- <pure build>` after any change, and `blood test` in CI: every case matches to the bar
in `DECISIONS.md`. A library is proved before the lift by every unit's cases at 100%; after it, by
`blood test` and the Blood tests you added. A mismatch is a bug in the port, never in the
cases; change a case only with the user's approval, and record why in `DECISIONS.md`.

After the lift, the Blood app no longer has to mirror the original's structure: the cases check
behavior at the app's edges, not its internals. Offer the user a reshape pass (merge units that
only existed because of the old layout, replace ported workarounds with idiomatic Blood, drop
indirection the recording forced), one change at a time, with replay passing after each.

To keep up with the original after that, rerun `record.sh` when the original's code changes, diff
`cases.jsonl`, and port any changed answer (the user decides whether following is wanted); a change
in the Blood port that breaks a case is a bug. Keep the original in place as reference until the
user says otherwise.

There is no shadow proxy in v1. If the user wants traffic compared before cutover, run the Blood
build beside the original and diff responses with a harness you write; report it as your own
harness, with what it did not cover.

Report to the user: replay results, gate results for every unit and the app, speed against the original where
you measured it, the coverage list with what stays uncovered, and every known behavior difference.
The user decides the cutover.

Do every cutover step you can yourself. For the steps only the user can do (deploys, DNS, secrets,
store listings, switching production traffic, retiring the original), write `blood/cutover.sh`: an
interactive bash script that walks them through one step at a time, says what to do and where,
waits for Enter, checks the result where a command can (the new executable answers, a health route
is up), and offers the way back at each step (the original kept beside the new app). Tell the user
to run it.

## Rules

1. Never declare the port finished, propose the switch-over or write a final report while a
   recorded case fails, a unit's gate fails, the coverage list has an entry neither covered nor
   accepted by the user, or the app still falls back to the original (fallback rate above zero).
   The report gives the counts and names what the user accepted as uncovered.
2. Never change a recorded case to make a port match. Changing one needs the user's approval
   (step 7) and a note in `DECISIONS.md`. Adding cases by extending `record.sh` is always allowed;
   deleting an id or changing what a recorded answer says is not.
3. Never normalize or loosen in the port. Noise is fixed in the recorder and recorded in
   `DECISIONS.md`; an `order` or line-count difference is decided by the user, never accepted
   silently, and never waived by you.
4. Never waive an uncovered entry, accept a gap or lower the equivalence bar on your own: present
   the entry, what it is and the case that could cover it; the user decides item by item. Never
   mark several as accepted with one blanket answer to a question they did not see.
5. Never edit `blood/<unit>/original/` copies or the original app to make the port's job easier;
   the original is the reference as it was. Never hand-edit `cases.jsonl` or `spec/approved.json`:
   the recorders and the user's approval are the only ways they change.
6. Never record personal data or secrets: made-up values, addresses at `example.com`.
7. A claim informs and never locks: renew it at each checkpoint; it lapses after two hours
   unrenewed and another session may take the unit and says so in the map.
8. Say what was tested, not more: report gate commands and results, the cases that ran, the
   uncovered entries and every unknown. A pass covers the recorded cases only, and bench numbers
   are from this machine.
