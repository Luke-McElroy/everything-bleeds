# everything-bleeds

A skill and docs for rewriting a program in [Blood](https://github.com/anomalyco/blood) and checking the port against the behavior recorded from the original. There is no everything-bleeds binary, package or MCP server.

- The loop lives in `skills/everything-bleeds/SKILL.md`; `whole-app.md`, `new-app.md` and `languages/` are references the skill loads.
- After editing anything under `skills/`, run `scripts/sync.sh` so the plugin copies and generated listings stay in sync. Run it before finishing a change.
- Check the worked example before finishing:

```sh
cd examples/hello
blood test && blood check && blood lint
```

- Never edit `cases.jsonl` by hand and never weaken or delete a test to make `blood test` pass. A recorded mismatch is a port bug or a deliberate behavior change that has to be re-recorded and reported.
- Docs: `README.md`, `docs/how-it-works.md`, `docs/install.md`. Blood syntax and commands: `blood guide` and the Blood skill installed with the toolchain.
