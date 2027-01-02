<p align="center">
  <img src="assets/banner.jpg" alt="Everything Bleeds: a red blood drop over a circuit board" width="1400" height="600" style="max-width:100%;height:auto;">
</p>

<h1 align="center"><img src="assets/icon.png" alt="" width="64" height="64" align="absmiddle"> Everything Bleeds</h1>

<p align="center"><b>Check a Blood port against the program it replaces.</b></p>

<p align="center">Record the original. Port it to Blood. Gate every unit.</p>

<p align="center">
<a href="#license"><img src="https://img.shields.io/badge/license-MIT-111111?style=flat&colorA=111111&colorB=b34a1a" alt="MIT license"></a>
<a href="https://github.com/anomalyco/blood"><img src="https://img.shields.io/badge/blood_tested-0.0.30-b34a1a?style=flat&colorA=111111&colorB=b34a1a" alt="Tested with Blood 0.0.30"></a>
<a href="https://github.com/Luke-McElroy/everything-bleeds/stargazers"><img src="https://img.shields.io/github/stars/Luke-McElroy/everything-bleeds?style=flat&colorA=111111&colorB=b34a1a&label=stars" alt="GitHub stars"></a>
<a href="https://github.com/Luke-McElroy/everything-bleeds/commits"><img src="https://img.shields.io/github/last-commit/Luke-McElroy/everything-bleeds?style=flat&colorA=111111&colorB=b34a1a" alt="Last commit"></a>
<img src="https://img.shields.io/badge/status-pre--alpha-b34a1a?style=flat&colorA=111111&colorB=b34a1a" alt="Pre-alpha">
</p>

Everything Bleeds is a skill for coding agents. It records what a program does, rewrites it in
[Blood](https://github.com/anomalyco/blood) — *a stupidly fast language for building anything*
([blood-lang.org](https://blood-lang.org)) — and checks the port against that recording, so the
verdict comes from the original's own answers instead of the agent's memory. It is the loop
[rust-anything](https://github.com/erkamyaman/rust-anything) runs for Rust, pointed at Blood.

> **Pre-alpha, and honest about it.** Blood is pre-alpha: no back-compat before 1.0, and its crypto
> and TLS packages are unaudited — do not ship tokens or terminate TLS with a port you cannot
> review. Everything Bleeds is a skill, these docs and one small Blood CLI of its own; there is no
> npm package, no MCP server and no telemetry.

[Give this to your agent](#give-this-to-your-agent) · [How it works](#how-it-works) · [The checker](#the-checker) · [Proof](#proof) · [Languages](#languages) · [Explore the repo](#explore-the-repo)

## Give this to your agent

Everything Bleeds is used through a coding agent. Copy a prompt, paste it to yours — it will read this repo's docs and set itself up.

| You want to | Prompt |
| --- | --- |
| Set the skill up in a project | [Install it](#install-it) |
| Port one file or function and prove it | [Port one unit](#port-one-unit) |
| Port an existing app without breaking it | [Port a whole app](#port-a-whole-app) |
| Start something new in Blood | [Start a new app](#start-a-new-app) |
| Decide whether a port is worth it first | [Is it worth porting?](#is-it-worth-porting) |

<a id="install-it"></a>

**Install it**

```text
Install Everything Bleeds in this project. Clone https://github.com/Luke-McElroy/everything-bleeds, read its AGENTS.md and docs/install.md, install Blood if needed, add the skill with `npx skills add Luke-McElroy/everything-bleeds`, build the CLI (`blood build -o everything-bleeds .`), and verify it with `./everything-bleeds gate examples/hello`. Report what you installed and anything that blocked you.
```

<a id="port-one-unit"></a>

**Port one unit**

```text
Use Everything Bleeds to rewrite <file or function> in Blood. Record the original's behavior first (cases.jsonl), port it to .blood, and don't stop until `everything-bleeds gate <unit-dir>` passes (if `everything-bleeds` isn't on PATH yet, build it from the Everything Bleeds checkout with `blood build -o everything-bleeds .` there and use that binary). Keep the original's error wording. Show me the plan before you port.
```

<a id="port-a-whole-app"></a>

**Port a whole app**

```text
Use Everything Bleeds to rewrite <app> in Blood, one unit at a time. Read skills/everything-bleeds/whole-app.md first, keep the original runnable, and gate every unit before you start the next one. Ask me before you cut over.
```

<a id="start-a-new-app"></a>

**Start a new app in Blood**

```text
Use Everything Bleeds to build <tool> as a new Blood CLI, spec first. Read skills/everything-bleeds/new-app.md, write the cases you will test against, and get my approval on them before you write code. Then run the new-app checks: `blood test`, `blood check`, `blood lint`, and `spec/replay.sh`.
```

<a id="is-it-worth-porting"></a>

**Is it worth porting?**

```text
Is <hot path> worth porting to Blood? Profile the original on a real workload first, tell me whether the time is in code a port could actually speed up, and only then port it and compare with blood bench. Report the numbers you measured.
```

The skill folder works with any agent that reads one.

| Agent | Where the skill goes in a project |
| --- | --- |
| Claude Code | `.claude/skills/` |
| Codex | `.agents/skills/` |
| OpenCode | `.opencode/skills/` |

Cursor, Copilot, and Gemini CLI use the same skill folder — see
[docs/install.md](docs/install.md#connect-your-agent).

**You will know it worked when your agent:**

- reads the original, `cases.jsonl` and `TASK.md` before it edits anything;
- edits only the Blood files — never `cases.jsonl`, never `original/`;
- finishes by running the gate and quoting its output, instead of summarizing it.

## How it works

```text
record ──> port ──> gate (coverage + blood test/check/lint) ──> blood build ──> blood bench
```

1. **Profile**, only if you want speed. Find the unit that spends the time. Code that mostly waits
   on the network, the disk or a child process gets nothing from a port.
2. **Record.** Run the original on inputs chosen for its edges and save every answer in
   `cases.jsonl`. That file is the ground truth, and nothing edits it by hand.
3. **Port.** Write the Blood version in `src/`, with one test per recorded case, named after its id.
4. **Gate.** `blood test`, `blood check` and `blood lint` have to pass, and every recorded case has
   to have a passing test. `everything-bleeds gate <unit-dir>` runs all of that in one command.

A port can pass every test you happened to write and still behave differently — on the boundary, on
the escaped character, on which of two invalid arguments is checked first. The recording is the
piece Blood's compiler cannot give you: it has never seen your old program.

The same loop runs one unit at a time inside a larger program: keep the original runnable, gate each
unit, then switch the entry point ([whole-app.md](skills/everything-bleeds/whole-app.md)). A new
tool written in Blood from the start has no original to record, so cases you approve stand in for
one ([new-app.md](skills/everything-bleeds/new-app.md)).

[The full loop, the commands and the rules](docs/how-it-works.md), including what a pass does not
prove, [what the recording cannot catch](docs/how-it-works.md#what-it-cant-catch) and
[what recording touches](docs/how-it-works.md#what-runs-and-what-it-touches) (the original's real
code, on test data).

## The checker

The repository ships a small Blood CLI, `everything-bleeds`, and it is optional. `record` runs a
unit's recorder twice and checks that the two runs agree; `coverage` checks that every recorded
case has a test; `diff-cases` compares two recordings; `gate` runs coverage plus `blood test`,
`blood check` and `blood lint`, and ends with `gate: pass`. The same binary keeps this repository's
generated skill copies in sync (`sync`, `verify`). [Build it and put it on
`PATH`](docs/install.md#building-the-tool); without it, the same steps run as the recorder and
Blood's own commands.

## Proof

<a id="try-it"></a>

A recorded port lives in `examples/`, runnable without an agent.

[`examples/hello`](examples/hello) is the whole loop on a toy unit: a small Node function
(`pageWindow`), a recording script, 12 recorded cases, and the Blood port with one test per case.

```text
coverage: 12/12 cases
gate: pass
```

Remove one clamp from the port and case 04 fails by name —
[the walkthrough is in the docs](docs/how-it-works.md#working-example).

This is a correctness proof, not a benchmark, and it says nothing about speed on real code. The rule
here is narrow: no speedup without a command, a machine, a date, and the losses listed beside it.

## Check this repo yourself

```sh
blood build -o everything-bleeds .
./everything-bleeds gate --allow-no-cases .
./everything-bleeds gate examples/hello
```

A pass shows the port matches the recording on those cases. It does not show the recording covered
every behavior, and it does not show the port is fast.

## Languages

Porting notes for TypeScript/JavaScript, Python, Rust and Go live in
[`skills/everything-bleeds/languages/`](skills/everything-bleeds/languages/). TypeScript/JavaScript
has a worked example here ([`examples/hello`](examples/hello)); Python, Rust and Go have notes and
no example yet.

## Explore the repo

- [docs/how-it-works.md](docs/how-it-works.md) — the loop in detail, the commands, what a pass does not prove
- [docs/install.md](docs/install.md) — install Blood, add the skill, build the CLI
- [skills/everything-bleeds/SKILL.md](skills/everything-bleeds/SKILL.md) — the loop as a skill, with the conventions an agent follows
- [examples/hello](examples/hello) — the worked port on a toy unit: original, recorder, cases, port, tests
- [tools/sync](tools/sync) — the sync tool's own recording; this repository is checked by its own loop

## Rules the loop keeps

- **Nothing edits `cases.jsonl` by hand.** That file is the ground truth the gate compares against.
- **Re-recorded twice, and the runs must agree.** `record` runs a unit's recorder twice and checks the two runs match.
- **No speedup without a command, a machine, and a date — losses listed beside wins.** A number without them is not a result you can check.
- **The original stays runnable beside the port.** It sits in the unit next to the Blood source, so any case can be re-recorded.

## Prior art

[rust-anything](https://github.com/erkamyaman/rust-anything) by
[Erkam Yaman](https://github.com/erkamyaman) is the parent of this repository and the source of the
loop, the document structure and much of the wording here. It does for Rust what this skill does
for Blood, with a full CLI behind it. [Blood](https://github.com/anomalyco/blood) is the language
and toolchain, and this skill defers to Blood's own skill for syntax, `std` and the CLI.

## License

Licensed under [MIT](./LICENSE-MIT). © [Luke McElroy](https://github.com/Luke-McElroy). Ports and
generated code in your repository are yours.

## Community

Bugs and requests in [issues](https://github.com/Luke-McElroy/everything-bleeds/issues).
Questions about Blood itself belong in [anomalyco/blood](https://github.com/anomalyco/blood).

Everything Bleeds has no coin or token and never will. A token using its name is not ours, takes no
money for this project, and is not endorsed.
