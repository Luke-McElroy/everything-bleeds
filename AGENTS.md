# everything-bleeds

A skill and docs for rewriting a program in [Blood](https://github.com/anomalyco/blood) and checking the port against the behavior recorded from the original. The repository also ships a small Blood CLI, `everything-bleeds` (root `package.blood` and `src/main.blood`), with repository commands `sync` and `verify` and case-checker commands `coverage`, `diff-cases`, `record` and `gate`. There is no MCP server.

- The loop lives in `skills/everything-bleeds/SKILL.md`; `whole-app.md`, `new-app.md` and `languages/` are references the skill loads.
- After editing anything under `skills/`, run `scripts/sync.sh` (a shim for the Blood tool) so the plugin and directory copies stay in sync. Run it before finishing a change.
- Build the CLI, then gate both packages before finishing a change. The root package has no recorded `cases.jsonl`, so its gate needs `--allow-no-cases`; the worked example has recorded cases. `gate [--allow-no-cases] <unit>` runs coverage, then `blood test`, `blood check` and `blood lint` (it does not build); the `blood` verbs remain the fallback (and the checker is optional):

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood build -o everything-bleeds .
./everything-bleeds verify
./everything-bleeds gate --allow-no-cases .          # root package (no cases.jsonl)
./everything-bleeds gate examples/hello              # worked example
python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl  # replayed sync cases
# fallback, same checks:
blood test && blood check && blood lint
cd examples/hello && blood test && blood check && blood lint && blood build
```

- CI (`.github/workflows/ci.yml`, GitHub Actions) runs exactly these checks: `policy-diff` on pull requests (`scripts/check-pr-policy.sh`), `gate` on ubuntu-24.04 only (build, verify, both gates, example build; the macOS gate runs locally on an arm64 Mac with the commands above — GitHub's hosted macOS arm64 runners repeatedly failed to be acquired and the `macos-14` label is unsupported, so macOS is local evidence, not a hosted check), `sync-cases` (the replay script above) and `mutation-selftest` (unclamped `page_window` must fail `gate`). `.github/upstream-sync.yml` runs a weekly agent triage and opens a review-only PR; setup, guardrails and how to test/disable it are in `docs/upstream-sync.md`. Workflows, `scripts/`, `AGENTS.md`, `**/original/**` and `**/cases.jsonl` are human-owned: PR policy rejects changes to them.
- The sync tool is a Blood port of the original shell script; `tools/sync/cases.jsonl` is its ground truth (replayed by CI via `scripts/check_sync_cases.py`; `tools/sync` is a recording unit, not a Blood package, so it has no `gate`/`case NN` tests). `examples/hello/cases.jsonl` is the ground truth for the `page_window` port. Never edit either `cases.jsonl` by hand and never weaken or delete a test to make `blood test` pass. A recorded mismatch is a port bug or a deliberate behavior change that has to be re-recorded and reported. Re-recording with `./everything-bleeds record examples/hello` (or `tools/sync`) runs the recorder twice and checks the two runs match.
- Layout and the recorded-case story are in `docs/how-it-works.md` (Codebase). Docs: `README.md`, `docs/how-it-works.md`, `docs/install.md`, `docs/upstream-sync.md`. Blood syntax and commands: `blood guide` and the Blood skill installed with the toolchain.
- `everything-bleeds record` supports `original/record.mjs`, `record.py`, `record.go` and `record.sh` only; Rust recorders use the manual double run `cargo run --example record` (see `skills/everything-bleeds/languages/rust.md`).
