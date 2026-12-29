# everything-bleeds

A skill and docs for rewriting a program in [Blood](https://github.com/anomalyco/blood) and checking the port against the behavior recorded from the original. The repository also ships a small Blood CLI, `everything-bleeds` (root `package.blood` and `src/main.blood`), with repository commands `sync` and `verify` and case-checker commands `coverage`, `diff-cases`, `record` and `gate`. There is no MCP server.

- The loop lives in `skills/everything-bleeds/SKILL.md`; `whole-app.md`, `new-app.md` and `languages/` are references the skill loads.
- After editing anything under `skills/`, run `scripts/sync.sh` (a shim for the Blood tool) so the plugin and directory copies stay in sync. Run it before finishing a change.
- Gate before finishing a change: the root package and the worked example both pass, after building the tool. `./everything-bleeds gate` runs coverage plus `blood test`, `blood check` and `blood lint` in one command; the `blood` verbs remain the fallback (and the checker is optional):

```sh
blood build -o everything-bleeds .
./everything-bleeds gate .                # root package
./everything-bleeds gate examples/hello   # worked example
# fallback, same checks:
blood test && blood check && blood lint
cd examples/hello
blood test && blood check && blood lint
```

- The sync tool is a Blood port of the original shell script; `tools/sync/cases.jsonl` is its ground truth. `examples/hello/cases.jsonl` is the ground truth for the `page_window` port. Never edit either `cases.jsonl` by hand and never weaken or delete a test to make `blood test` pass. A recorded mismatch is a port bug or a deliberate behavior change that has to be re-recorded and reported. Re-recording with `./everything-bleeds record tools/sync` (or `examples/hello`) runs the recorder twice and checks the two runs match.
- Layout and the recorded-case story are in `docs/how-it-works.md` (Codebase). Docs: `README.md`, `docs/how-it-works.md`, `docs/install.md`. Blood syntax and commands: `blood guide` and the Blood skill installed with the toolchain.
