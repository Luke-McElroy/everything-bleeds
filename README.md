<h1 align="center">Everything Bleeds</h1>

<p align="center"><b>Check a Blood port against the program it replaces.</b></p>

<p align="center">
<a href="#license"><img src="https://img.shields.io/badge/license-MIT-111111?style=flat&colorA=111111&colorB=b34a1a" alt="MIT license"></a>
<a href="https://github.com/anomalyco/blood"><img src="https://img.shields.io/badge/blood-0.0.26-b34a1a?style=flat&colorA=111111&colorB=b34a1a" alt="Built for Blood"></a>
<a href="https://github.com/Luke-McElroy/everything-bleeds/stargazers"><img src="https://img.shields.io/github/stars/Luke-McElroy/everything-bleeds?style=flat&colorA=111111&colorB=b34a1a&label=stars" alt="GitHub stars"></a>
<img src="https://img.shields.io/badge/status-pre--alpha-b34a1a?style=flat&colorA=111111&colorB=b34a1a" alt="Pre-alpha">
</p>

Everything Bleeds is a skill for coding agents: it records what a program does, rewrites it in
[Blood](https://github.com/anomalyco/blood), and checks the port against that recording.
Blood is *a stupidly fast language for building anything* ([blood-lang.org](https://blood-lang.org)).
Everything Bleeds is the loop [rust-anything](https://github.com/erkamyaman/rust-anything) runs
for Rust, pointed at Blood. It also gives that loop to other codebases: a small Blood checker CLI
runs a unit's recorder, checks every recorded case has a test, diffs re-recordings and gates the
port in one command. Anything you port, bleeds into Blood.

The repository is written in Blood too: it ships a small Blood CLI, `everything-bleeds`, that
keeps the skill's generated copies in sync (`sync`), checks them (`verify`), and gives the porting
loop a checker of its own (`record`, `coverage`, `diff-cases`, `gate`) for the `cases.jsonl`
convention. The sync port is itself a port, checked against recorded cases in
`tools/sync/cases.jsonl`.

> **Pre-alpha, and honest about it.** Blood is pre-alpha: no back-compat before 1.0, and parts of
> its crypto and TLS (`std.crypto`, `std.hash`, `pkg/tls`, `pkg/jwt` and friends) are
> unaudited. Everything Bleeds is a skill and these docs, plus one small Blood CLI of its own for
> `sync`, `verify` and the case checker; there is no npm package and no MCP server. The porting
> loop still drives Blood's own commands, and the checker is optional. Do not use it to ship
> tokens or TLS-terminating services.

[Install](#install) · [Is Blood worth it?](#is-blood-worth-it) · [Try it](#try-it) · [Where should I start?](#where-should-i-start) · [Results](#results) · [Languages](#languages) · [Commands](#commands) · [Privacy](#security-and-privacy) · [How it works](docs/how-it-works.md)

## Install

Everything Bleeds needs two things: the Blood toolchain and the skill folder. Nothing else.
Building the repository's own `everything-bleeds` CLI is optional: it adds the checker commands
(`record`, `coverage`, `diff-cases`, `gate`), which work on any unit directory; without it the
loop runs on the recorder and Blood's own commands. See
[Building the tool](docs/install.md#building-the-tool).

**1. Install Blood** (macOS 15+ arm64, Linux x86-64-v3 or Linux arm64; Clang 16+ to compile).
Check the [latest release](https://github.com/anomalyco/blood/releases), then download, read
and run the installer:

```sh
curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.sh -o install.sh
# read install.sh, then:
sh install.sh
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

**2. Add the skill to your agent.**

```sh
npx skills add Luke-McElroy/everything-bleeds                     # Claude Code, Codex, Cursor, OpenCode, ...
npx skills add Luke-McElroy/everything-bleeds -g -a claude-code   # or globally, for one agent
```

Or install the plugin: `claude plugin marketplace add Luke-McElroy/everything-bleeds` then
`claude plugin install everything-bleeds@everything-bleeds`; for Codex,
`codex plugin marketplace add Luke-McElroy/everything-bleeds` then
`codex plugin add everything-bleeds@everything-bleeds`.

[Blood platforms, manual archives and agent wiring](docs/install.md) · [How it works](docs/how-it-works.md)

## Is Blood worth it?

There is no `worth-it` command in this repository. What Blood gives you is its own profiler and
benchmarker; use them before deciding.

- If your program is mostly waiting (network, disk, child processes), a port does not shorten
  the wait. Keep the original.
- If the hot path is a tight loop over strings, bytes or numbers, Blood has a real chance to be
  faster. Port that unit, and `blood bench` tells you whether it is.
- If you only want a faster program and the original is already fast enough, keep the original.
- Blood is pre-1.0 and its package ecosystem is young. A port is a maintenance commitment
  written in a language that still changes.

Two reasons to port without speed at all: you want one static binary with no runtime on the
target machine, or you want the behavior you care about pinned by recorded cases from here on.
Either way, the check is the point.

## Try it

[`examples/hello`](examples/hello) is the whole loop without an agent: a small Node function
(`pageWindow`), a recording script, 12 recorded cases and their Blood port.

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

With the `everything-bleeds` checker on `PATH` (built from this repository, see
[Building the tool](docs/install.md#building-the-tool)), the same loop runs in two commands:

```sh
everything-bleeds record .   # runs original/record.mjs twice and compares
everything-bleeds gate .     # coverage + blood test + blood check + blood lint
```

```text
recorded: 12 cases
stable: yes
coverage: 12/12 cases
gate: pass
```

`gate` also prints the output of `blood test`, `blood check` and `blood lint`; `gate: pass` is its
final line, and it exits 1 on any failure.

### Catch a mistake in the port

Delete the clamp on `start` in [`src/pages.blood`](examples/hello/src/pages.blood):

```diff
-    let start = std.num.min((page - 1) * per_page, total)
+    let start = (page - 1) * per_page
```

```text
hello.pages.case 04: page past the end clamps (depth 0, Direct) native
  fail cases=1: blood failure: assert failed in hello:hello.pages.case 04: page past the end clamps (src/pages_tests.blood:19)

listed=0 picked=12 executed=12 passed=11 failed=1 skipped=0 refused=0
```

Case 04 recorded that a page past the last one clamps to `total` instead of failing. The
unclamped port is wrong, and `blood test` names the case. Put the line back and rerun;
`passed=12` again. That is the whole idea: the recording, not the agent's opinion, is the
verdict. [What the recording missed](docs/how-it-works.md#what-it-cant-catch) is written down
next to the example, not hidden.

**What a pass means.** `blood test`, `blood check` and `blood lint` all pass, and every line of
`cases.jsonl` has a passing test named after its id. It means the port matches the original on
the inputs that were recorded. Inputs nobody recorded can still differ.

For your own project, the skill in [`skills/everything-bleeds/`](skills/everything-bleeds) has
the agent write a recording script for one unit, write `src/<unit>.blood` and one test per
case, then run Blood's commands until the verdict is green or the disagreement is understood.

## Where should I start?

| Your question | First step |
| --- | --- |
| Is Blood installed and working? | `blood --version`, then `blood new app && cd app && blood test`. |
| Is my code a good fit? | `blood profile <entry>` on a real workload, and read [Is Blood worth it?](#is-blood-worth-it). |
| How does the loop look end to end? | Read [`examples/hello/TASK.md`](examples/hello/TASK.md) and run the [Try it](#try-it) commands. |
| Which unit should move first? | Pick one small, hot, self-contained function or CLI module. `blood map --outline` shows the shape the port should have. |
| What does a Blood function or package do? | `blood show --docs <sym>`, `blood guide <topic>`. |
| How do I keep my agent from faking a pass? | [Never loosen a verdict](docs/how-it-works.md#never-loosen-a-verdict). |
| Can I add a library instead of writing it? | `blood pkg add <name>` for one of Blood's existing packages. |
| How do I gate a unit in one command? | `everything-bleeds gate <unit-dir>` (coverage + `blood test` + `blood check` + `blood lint`), after building the checker and putting it on `PATH`. |
| How does this repo keep the skill copies in sync? | `scripts/sync.sh`, or build the root package (`blood build -o everything-bleeds .`) and run `./everything-bleeds sync` or `./everything-bleeds verify`. |

## Why

A port can pass every test you happened to write and still behave differently. Hand-picked
unit tests cover the lines you thought about; they rarely cover the boundary, the escaped
character, the second-invalid-argument ordering. Blood's compiler will catch what the types
and effects say, but it has never seen your old program.

The recording is the piece Blood cannot give you. Run the original on inputs chosen for its
edges, save the answers, and make the port answer the same on that same list. In the example,
case 04 (clamp past the end) and case 11 (perPage is checked before page) were chosen for
exactly that reason. The loop then has an answer that does not depend on the implementer's
memory:

```
record ──> port ──> blood test ──> gate: coverage + check + lint ──> blood build ──> blood bench
```

[How it works](docs/how-it-works.md) walks the loop, what each command decides and what it
cannot catch.

## Results

**No real-world ports yet.** The only data in this repository is the example: 12 of 12 recorded
cases pass, `blood check` and `blood lint` are clean, and `blood build --release` produces a
working `hello` binary. That is a toy function; it says nothing about speed on real code.

We will not quote a speedup until there is a run you can repeat, with the command, the machine
and the date. Until then, measure your own unit with `blood bench` and `blood profile`.

## How it works

For one unit: record what the original does, write the Blood port, make one test per recorded
case, and run Blood's commands until they pass. `blood check` and `blood lint` are the gate;
`blood bench` tells you whether the port is faster. [The loop in detail](docs/how-it-works.md#the-loop).

<details>
<summary>Porting checklist</summary>

1. **Profile first.** `blood profile <entry>` (or your own timing) on a real workload. Port the
   hot unit, not the easy one.
2. **Keep the original beside the port.** `original/` stays, runs, and is what the recording
   script imports. Do not edit it while porting.
3. **Record edges, not examples.** Empty, zero, one past the end, both-invalid ordering, non-ASCII
   text, overflow edges. Save `{id, fn, args, ok|error, note}` per case; never hand-edit it.
4. **One test per case, named by id.** A missing test is visible; a failing test names the case.
5. **Port effects honestly.** Use `fails` for the errors the original throws, `needs` for what
   the code requires (`std.sys.Stdio`, ...), and keep the recorded error message reachable.
6. **Run the gate.** `everything-bleeds gate <unit-dir>` covers `blood test`, `blood check`,
   `blood lint` and one-test-per-case coverage in one command; without the tool, run the three
   `blood` commands and check coverage yourself. The verdict is their output, not the agent's
   summary.
7. **Report gaps.** Inputs you could not record or could not represent go in `TASK.md` and the
   final report (the example notes that values beyond `u64` are not recorded).
8. **Measure separately.** `blood bench` before calling it faster; correctness has nothing to
   do with speed.

</details>

### Whole apps

The loop runs one unit at a time inside a larger program: keep the original runnable, write a
task and recording for each unit, port and verify it, then switch the entry point and rerun
the previous units' tests. For a CLI or server the units are the subcommands or handlers you
can exercise without a network. There is no shadow proxy, HTTP capture or front-door tool in
this repository; the check is the recorded cases, the checker CLI and Blood's commands. See
[`skills/everything-bleeds/whole-app.md`](skills/everything-bleeds/whole-app.md).

**Only have the original program?** That is the normal case. Write the recording script so it
imports (or invokes) the original, and let the agent choose inputs from the code it reads.
Another app started in Blood instead: [`new-app.md`](skills/everything-bleeds/new-app.md).

### This repository's own code

The repository is checked by its own loop. `tools/sync/cases.jsonl` is the ground truth for the
`everything-bleeds sync` port (`tools/sync/original/` holds the original shell behavior), and
[`examples/hello/cases.jsonl`](examples/hello/cases.jsonl) is the ground truth for the
`page_window` port. Neither is edited by hand. [How it works](docs/how-it-works.md#codebase) has
the layout.

## Languages

| Language you port from | Status | Checked on |
| --- | --- | --- |
| TypeScript/JavaScript | Skill | [`examples/hello`](examples/hello): a Node original recorded into 12 cases and ported by hand (no agent) |
| Python | Skill | No worked example in this repository yet |
| Rust | Skill | No worked example in this repository yet |
| Go | Skill | No worked example in this repository yet |

**Skill** means the loop and language notes cover it; **Verified** will mean ported end to end
on real code someone else wrote and checked in this repository. Nothing is Verified yet.
Language notes live in [`skills/everything-bleeds/languages/`](skills/everything-bleeds/languages/).

## Commands

The porting loop runs on Blood's own commands, with the repository's small checker CLI for the
`cases.jsonl` steps; the skill decides when to run them and what to check. `blood --help` is the
full list of Blood's commands.

The repository's own tool is `everything-bleeds`, built from the root Blood package:

```sh
blood build -o everything-bleeds .
./everything-bleeds sync     # copy skills/everything-bleeds into plugin/ and directory/
./everything-bleeds verify   # check the generated copies match skills/
scripts/sync.sh              # shim that calls the Blood tool
```

Build the binary once from a checkout of this repository and put it on `PATH`; the same binary
checks a unit directory in any repository you are porting (`examples/hello` is a sample `<unit-dir>`):

| Command | What it does | Output |
| --- | --- | --- |
| `everything-bleeds record <unit-dir>` | Runs `original/record.{mjs,py,go,sh}` twice and compares the two runs. Exits 1 if the recorder fails or the runs differ. | `recorded: N cases`, then `stable: yes` or `stable: no` |
| `everything-bleeds coverage <unit-dir>` | Checks every id in `cases.jsonl` has a `case NN` test in `src/*_tests.blood`. Exits 1 if any is missing. | each missing id, then `coverage: X/Y cases` |
| `everything-bleeds diff-cases <old> <new>` | Compares two recordings by id: added, removed and changed cases. Exits 1 if anything differs. | the added, removed and changed ids |
| `everything-bleeds gate <unit-dir>` | Runs coverage, then `blood test`, `blood check` and `blood lint` in one command. Exits 1 on any failure. | each step's output, then `gate: pass` |

These are Blood's commands:

| Loop step | Command | What it does |
| --- | --- | --- |
| Learn Blood | `blood guide [topic]` | Offline cards: overview, `std`, `language`, `effects`, `testing`, `perf`, `packages`, `traps`. |
| Inspect and find | `blood map [--outline]`, `blood show [--docs \| --sig] <sym>` | Structure of a package and docs or signatures of one symbol. |
| Profile | `blood profile <entry>` | Where a Blood build spends its time; `--alloc`, `--lines`, `--callers`, `--compare`. |
| Record the original | `everything-bleeds record <unit-dir>`, or your runtime, e.g. `node original/record.mjs` | Runs the original on chosen inputs and writes `cases.jsonl`. Not a Blood command. |
| Test | `blood test` (`-k`, `--list`, `--seed`, `--fuzz`, `--replay`, `--show-output`) | Runs sibling `*_tests.blood` and the code they reach. The main verification step; exits `2` on zero matches. |
| Check | `blood check` | Compiler and effect checks: types, `needs`/`fails`, ownership. |
| Lint | `blood lint` (preview fixes: `blood lint --fix --dry-run`) | Style, naming, dead code. |
| Build | `blood build` (release: `blood build --release`) | Builds the package or binary. |
| Run | `blood run [-- ARGS...]` | Runs the package without a separate build step. |
| Bench | `blood bench [-k SUBSTR] [--compare REF]` | Times Blood benchmarks. |
| Add a package | `blood pkg add <name>` | Uses one of Blood's existing packages instead of hand-rolling it. |

## Security and privacy

Everything Bleeds is instructions and docs plus one small Blood CLI built from this repository.
It has no npm package, no MCP server, no telemetry and no account; it sends nothing anywhere.
What reaches the network is what you or your agent run:
Blood itself (`blood pkg add`, `blood update`), the installer when you fetch it, and your
agent's own model. Recorded cases are real inputs and outputs of the original; read
`cases.jsonl` before committing it or pasting it anywhere.

Recording runs the original program's real code. Work on a copy, use test data only, and do
not record against production credentials or databases. Blood is pre-alpha and its crypto and
TLS packages are unaudited — do not hold keys or terminate TLS with a port you cannot review.

## Prior art

[rust-anything](https://github.com/erkamyaman/rust-anything) by
[Erkam Yaman](https://github.com/erkamyaman) is the parent of this repository and the source of
the loop, the document structure and much of the wording here. It does for Rust what this
skill does for Blood, with a full CLI behind it. If you need that depth for Rust, use it.
[Blood](https://github.com/anomalyco/blood) is the language and toolchain; its skill
(`blood` in your agent's skills) is the reference for syntax, `std` and the CLI, and this
skill defers to it. The whole-app workflow structure follows what rust-anything adapted from
Matt Pocock's agent skills.

## License

Licensed under [MIT](./LICENSE-MIT). © [Luke McElroy](https://github.com/Luke-McElroy). Ports and
generated code in your repository are yours.

Unless you explicitly state otherwise, any contribution you intentionally submit for inclusion
in everything-bleeds is licensed under MIT, without any additional terms or conditions.

## Community

Bugs and requests in [issues](https://github.com/Luke-McElroy/everything-bleeds/issues).
Questions about Blood itself belong in [anomalyco/blood](https://github.com/anomalyco/blood).

### No crypto token

Everything Bleeds has no coin or token and never will. A token using its name is not ours,
takes no money for this project, and is not endorsed. Please don't buy it.
