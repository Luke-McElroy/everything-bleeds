# Upstream sync (optional scheduled agent)

`everything-bleeds` can watch [erkamyaman/rust-anything](https://github.com/erkamyaman/rust-anything)
weekly, triage the next **chunk** of new commits (up to 40 non-merge commits along upstream's
first-parent mainline per run, best effort across a single mainline merge), port
Blood-relevant behavior behind the repository's own policy and gates, and open **one pull request
with auto-merge enabled**: the PR merges (squash) once the required CI checks pass. The agent never
pushes to `main` and never merges directly. The policy job **fails closed** whenever the triage
asks for a human decision, is missing, or lacks the exact final `No human decision needed.`
verdict line — no PR is opened, no auto-merge is enabled, and the watermark is not advanced. A
zero-portability chunk or an empty patch likewise stops for human review instead of
auto-advancing. A person can still read the triage and intervene before checks finish.

- Workflow: `.github/workflows/upstream-sync.yml`
- Prompt: `.github/upstream-prompt.md` (human-owned; not in any PR allowlist)
- Watermark: `.github/upstream-state.json`
- Policy + gates: `scripts/check-pr-policy.sh`, `scripts/check_sync_cases.py`, `everything-bleeds gate`
- CI that runs on the opened PR: `.github/workflows/ci.yml` (`gate`, `sync-cases`,
  `mutation-selftest`) and `.github/workflows/policy.yml` (`policy-diff` on
  `pull_request_target`)

It is **off until a human completes the one-time setup below**. Unconfigured scheduled runs are a
no-op that ends with a warning; a manual dispatch fails loudly and names the missing pieces. Once
the sync is configured, `guard` fails loudly (scheduled runs included) if the repository's
"Allow auto-merge" setting is not enabled.

## How it runs

```text
schedule (Mon 06:23 UTC) or workflow_dispatch
        |
        v
+---------------- guard (read-only) ------------------------------------------+
| open PR on an upstream-sync/ branch ? -> notice, stop success               |
| read .github/upstream-state.json reviewed_through (40-char hex)             |
| read upstream main sha (gh api repos/erkamyaman/rust-anything/commits/main) |
| equal ? -> notice, stop success                                             |
| fetch upstream main read-only; assert reviewed_through is an ancestor of    |
|   upstream main (fail loudly on rewritten history)                          |
| chunk_end = furthest first-parent mainline commit after reviewed_through    |
|   whose from..candidate has <= 40 non-merge commits, or upstream main when  |
|   the whole range fits (single mainline merge may exceed 40; see below)     |
|   (logs chunk non-merge count and total non-merge commits ahead)            |
| missing vars/secrets ? scheduled: warning + stop success                    |
|                        workflow_dispatch: fail naming what is missing       |
| allow_auto_merge != true ? fail loudly (once configured)                     |
+-----------------------------------------------------------------------------+
        | proceed=true && configured=true
        v
+---------------- agent (contents: read, 45m timeout) ------------------------+
| checkout fetch-depth 0, persist-credentials: false                          |
| git fetch upstream main -> refs/remotes/upstream/main (read-only, never     |
|   merged); assert fetched == guard upstream sha and recompute chunk_end     |
|   with the identical first-parent algorithm; list commits                   |
|   reviewed_through..chunk_end; record base-commit.txt = HEAD                |
| install Blood 0.0.30 (SHA-256 pinned)                                        |
| setup-node + npm install -g @opencode/cli@2.7.0                             |
| opencode run --standalone --auto --archived --format json                   |
|   --model "$OPENCODE_MODEL" "$PROMPT"                                       |
|   PROMPT from .github/upstream-prompt.md; {{FROM_SHA}}=reviewed_through,    |
|   {{UPSTREAM_SHA}}=chunk_end (so the agent only triages the chunk)          |
| collect patch (git add -A; git diff --cached --binary, triage excluded),    |
|   upstream-triage.md (only if present and non-empty), opencode-agent.jsonl, |
|   upstream-commits.txt, base-commit.txt; always() so failures upload       |
| upload artifact: upstream-sync                                              |
+-----------------------------------------------------------------------------+
        | agent success
        v
+---------------- policy (contents: read; needs guard + agent) ---------------+
| clean checkout of default branch (full history)                             |
| download artifacts; copy to evidence (base.txt, patch.diff, patch.sha256,   |
|   triage, agent log, commits); missing artifacts fail loudly               |
| triage contract (fail-closed): non-empty upstream-triage.md whose LAST     |
|   non-empty line is exactly "No human decision needed." (trimmed, case-    |
|   insensitive, period required); every other line (whitespace-collapsed,   |
|   plus collapsed remaining text) must not match /human[\s_-]*decision/i —  |
|   missing/empty triage fails (never skipped)                               |
| assert policy checkout HEAD == evidence base.txt (agent's base sha)        |
| fail if patch.diff is empty ("agent produced empty patch; no PR created —  |
|   watermark not advanced")                                                  |
| apply patch + bump state file reviewed_through to chunk_end on a           |
|   candidate commit; record candidate tree hash in evidence/tree.txt        |
| bash scripts/check-pr-policy.sh --bot origin/main  (bot allowlist: skill  |
|   trees + state bump only, regular files; no src/, manifests, examples)     |
| install Blood; blood build -o everything-bleeds .                          |
| ./everything-bleeds verify                                                  |
| ./everything-bleeds gate --allow-no-cases .                                 |
| ./everything-bleeds gate examples/hello                                     |
| blood build in examples/hello                                               |
| python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl |
| mutation selftest (unclamped page_window in a scratch copy must fail gate   |
|   on case 04; same checks as ci.yml mutation-selftest)                      |
| upload artifact: upstream-policy-evidence (policy.txt, gates.txt,           |
|   mutation-selftest.txt, gate-summary.md, base.txt, patch.sha256, tree.txt, |
|   agent patch/triage/log/commits)                                           |
+-----------------------------------------------------------------------------+
        | policy success
        v
+---------------- publish (contents: write, pull-requests: write; needs        |
|   guard + agent + policy) ---------------------------------------------------+
| clean checkout of default branch, persist-credentials: false                |
| mint GitHub App token: contents write + pull-requests write (no workflows,  |
|   no issues)                                                                |
| assert checkout HEAD and origin/main == evidence base.txt (if main moved,   |
|   fail: never publish an ungated tree)                                      |
| assert sha256(agent patch.diff) == evidence patch.sha256 and patch non-empty|
| apply agent patch, remove upstream-triage.md, re-assert state              |
|   reviewed_through == FROM_SHA, bump reviewed_through to chunk_end, commit  |
|   on upstream-sync/<yyyy-mm-dd>-<chunk_end7>-r<run_id>-a<run_attempt>       |
| assert committed tree hash == evidence tree.txt (exact policy-validated tree)|
| push branch with the App token                                              |
| gh pr create --base main --title "upstream-sync: <from>..<chunk_end>"       |
|   body = auto-merge note + triage + gate summary (no label)                |
| gh pr merge <pr_url> --auto --squash (App token; never self-approves)       |
+-----------------------------------------------------------------------------+
```

Notes:

- The patch must be non-empty: a chunk where the agent found nothing to port (or only wrote a
  triage) fails `policy` with "agent produced empty patch; no PR created — watermark not
  advanced". No state-only PR is opened; a person reviews the triage in the artifacts/logs and
  decides how to proceed. This matches the fail-closed philosophy: an empty or parse-only agent run
  can never advance the watermark past untriaged commits.
- If `main` moved during the run so the agent/policy base, `origin/main` or the state file no
  longer matches, `policy`/`publish` fail instead of overwriting or publishing an ungated tree.
  The watermark advances only to the chunk end and only when the PR merges: commits after the
  chunk stay untriaged until the next run picks them up. `delete_branch_on_merge` is enabled on
  the repository, so the PR branch is removed after merge.
- The publish branch name includes the run id and attempt
  (`upstream-sync/<date>-<chunk_end7>-r<run_id>-a<run_attempt>`), so a rerun or retry never
  collides with a non-fast-forward push of the same chunk.
- No label is created or applied: the App token needs no `issues: write`, and `guard` detects an
  open sync PR by its `upstream-sync/` head branch prefix.

**Backlog at introduction.** At the time this chunked loop was added, upstream was 542 commits
ahead of `c4ad38a` (337 non-merge); only 3 were portable into the skill and were landed by hand.
Chunks drain the rest over successive weekly runs (up to 40 non-merge commits each along the
first-parent mainline), each re-confirming the already-ported ones as `already-covered`. Do **not**
re-baseline `reviewed_through` to upstream HEAD to skip the backlog: that choice was rejected.

## Guardrails

- **One PR at a time.** The guard stops (success) when an open PR has an `upstream-sync/` head
  branch. `concurrency: upstream-sync` with `cancel-in-progress: false` prevents overlapping runs.
- **Auto-merge after green, never direct push.** The agent job has `contents: read` and
  `persist-credentials: false`; it cannot push. Only `publish` can write, and it pushes only a
  new `upstream-sync/<date>-<shortsha>-r<run_id>-a<run_attempt>` branch, opens a PR and runs
  `gh pr merge --auto --squash` with the App token. Nothing pushes `main`; a branch ruleset
  (below) enforces PR-only merges and the required CI checks on `main`. The bot never
  self-approves (no approval review is created). The repository's "Allow auto-merge" setting is
  required; `guard` fails loudly when the sync is configured but auto-merge is disabled.
- **Chunked state advance (first-parent bounded).** `guard` walks upstream's first-parent mainline
  after `reviewed_through` and picks the furthest mainline commit whose `from..candidate` range
  has at most 40 non-merge commits, or upstream `main` when the whole range fits. If a merge on
  the mainline brings in more than 40 non-merge commits in one step, the cap is best effort: the
  furthest candidate within the cap is used, and if even the first mainline step exceeds 40 that
  step is taken anyway so progress is monotone and never stalls (a chunk can therefore contain
  more than 40 non-merge commits only in that single-merge case). `chunk_end` always descends
  from `reviewed_through` and is strictly newer; `reviewed_through` must be an ancestor of
  upstream `main` (checked with `git merge-base --is-ancestor`), which rules out divergent-commit
  ping-pong. The agent job recomputes the exact same `chunk_end` and fails on mismatch.
  `policy`/`publish` advance `reviewed_through` only to that chunk's end SHA; the watermark moves
  only when the auto-merge PR merges. A chunk whose agent changes exceed 30 files or 1500 lines
  fails `policy` (the agent must prioritize, skip the excess with a reason, or flag a human
  decision). The 45-minute agent timeout is unchanged.
- **Triage contract (fail-closed).** Auto-merge is only safe if the triage is complete and never
  hides a decision that belongs to a person. `upstream-triage.md` is required and non-empty; a
  missing or empty triage fails `policy` (the guard never skips). Its **last non-empty line**,
  trimmed and case-insensitive, must be exactly `No human decision needed.` (trailing period
  required). On top of that, every other line — whitespace-collapsed so `human decision`,
  `Human  decision`, `human-decision`, `human_decision` all match, plus the whitespace-collapsed
  remaining text so `human\ndecision` across a newline matches — must not match
  `/human[\s_-]*decision/i`. Only the final verdict line may mention a human decision; an earlier
  line that repeats the verdict sentence fails too. When any commit or port needs a human decision
  (a re-record, ambiguity, or a scope/overflow decision), the prompt tells the agent to explain
  it in the triage and **not** end with the verdict; `policy` fails, so no PR is opened, no
  auto-merge is enabled, the watermark is not advanced, and the triage stays in the CI run's
  `upstream-sync`/`upstream-policy-evidence` artifacts and logs. This guard is the backstop for
  dropping the required human approval on `main`.
- **No edits to ground truth, harness or human-owned files.** The prompt forbids touching
  `**/cases.jsonl`, `**/original/**`, `.github/workflows/**`, `.github/actions/**`,
  `.github/upstream-prompt.md`, `scripts/**`, `AGENTS.md` and `.github/upstream-state.json`;
  `scripts/check-pr-policy.sh` enforces it independently for **all** PRs (human or bot) and also
  limits changes to the allowlist (`src/**`, `skills/**`, `plugin/**`, `directory/**`,
  `docs/**`, `examples/**`, `tests/**`, `.github/upstream-state.json`, `README.md`,
  `LICENSE-MIT`) and to at most 30 files and 1500 changed lines. `.github/upstream-prompt.md` is
  **human-only** and is not in the allowlist (default-deny rejects any other `.github/**` path
  too). The state file is allowed only as the single bump and still counts toward the limits.
  In **bot mode** (`--bot`, used by the sync `policy` job) the allowlist narrows further to
  `skills/everything-bleeds/**` and its two generated mirrors
  (`plugin/skills/everything-bleeds/**`, `directory/skills/everything-bleeds/**`), plus the
  state-file bump made by publish, and symlinks/submodules are rejected. `src/**`,
  `package.blood`, `workspace.blood`, `examples/**`, `docs/**`, `README.md` and plugin manifests
  are therefore all off-limits to a zero-approval auto-merge bot PR.
- **Policy runs from base code (`policy-diff` in `policy.yml`).** The required `policy-diff`
  context is reported by `.github/workflows/policy.yml`, which runs on `pull_request_target`,
  checks out the BASE sha, fetches the PR head read-only and runs the base revision's
  `scripts/check-pr-policy.sh <base> <head>`. A PR can never rewrite the policy that judges it.
  Do **not** relax that job to check out, source or execute anything from the PR head.
- **Gates are re-run on a clean checkout.** The `policy` job applies the patch to a fresh
  checkout of the default branch, verifies its base commit equals the agent's base, runs
  `verify`, both gates, the `examples/hello` build, the sync-case replay, and the mutation
  selftest (the same unclamped-`page_window` check as CI's `mutation-selftest`); `publish`
  cannot start unless `policy` succeeds, and `publish` re-checks the base commit, patch hash and
  resulting tree hash against policy's evidence before pushing.
- **Untrusted upstream text.** Upstream commits and files are fetched read-only and read as data.
  The prompt is a fixed repository file, is passed as a quoted argument (never interpolated into
  `eval` or a shell string with upstream text), and the agent has no write token. Upstream can
  still try prompt injection in commit messages/files: the policy check, clean-checkout gates,
  mutation selftest and triage contract guard are the backstop; a human can still review or close
  the PR before checks finish.
- **Pinned toolchain.** Blood 0.0.30 is downloaded from its release and checked against the
  pinned SHA-256 (also cross-checked against the release's `SHA256SUMS.txt`); the OpenCode CLI
  is pinned to `@opencode/cli@2.7.0`; GitHub Actions are pinned to commit SHAs.
- **Never loosen a verdict; re-recording is human-only.** The prompt tells the agent to stop
  rather than weaken a test or edit a recording; a deliberate behavior change is written up in
  the triage as needing a human decision and left unedited for a person. `**/cases.jsonl` is
  rejected by `check-pr-policy.sh` on **all** PRs (human and bot), so a deliberate
  behavior-change re-record is done by a human committing directly to `main` after running
  `everything-bleeds record` and the local gates (or via a temporary admin push if a ruleset
  bypass is needed). Bot PRs can never re-record; they must fail closed to a human.

## One-time human setup

You need admin on the repository (or fork) and `gh` authenticated (`gh auth login`). The setup
below is for `OWNER/REPO` (the fork or repository that should run the sync).

### 1. Create and install a GitHub App

1. GitHub → Settings → Developer settings → GitHub Apps → **New GitHub App**.
2. Name and homepage URL: anything (the homepage is not used).
3. **Webhook**: uncheck **Active** (no webhook is needed).
4. **Repository permissions**:
   - **Contents: Read and write** (push the branch)
   - **Pull requests: Read and write** (open the PR, enable auto-merge)
   - Metadata: Read-only (granted automatically)
   - Leave **Workflows: No access** and **Issues: No access** (do **not** grant them; the sync
     never edits workflows and uses no labels)
5. **Where can this GitHub App be installed?**: Only on this account.
6. **Create GitHub App**. Note the **App ID** on the app's settings page. Under
   **Private keys**, click **Generate a private key** and save the `.pem` file.
7. **Install App** → choose the account → **Only select repositories** → pick `OWNER/REPO`.
   (If you later change the App permissions, accept the new permission request on the installation.)

The workflow mints short-lived installation tokens in the `publish` job only, requesting only
`contents: write` and `pull-requests: write`; the app itself should also lack the workflows and
issues permissions.

### 2. Set repository variables and secrets

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `OPENCODE_MODEL` | OpenCode model id in `provider/model` form (for example `anthropic/<model>`; list what your key can use with `opencode models` after exporting `ANTHROPIC_API_KEY`) |
| Variable | `APP_ID` | The GitHub App's numeric App ID |
| Secret | `APP_PRIVATE_KEY` | The full contents of the generated `.pem` file |
| Secret | `ANTHROPIC_API_KEY` | API key for the model provider (Anthropic by default; if you pick another provider, change the env var and model in the workflow and prompt accordingly) |

With `gh`:

```sh
gh variable set OPENCODE_MODEL --repo OWNER/REPO --body "anthropic/<model>"
gh variable set APP_ID --repo OWNER/REPO --body "123456"
gh secret set ANTHROPIC_API_KEY --repo OWNER/REPO
gh secret set APP_PRIVATE_KEY --repo OWNER/REPO < path/to/your-app.private-key.pem
```

(Newer `actions/create-github-app-token` releases also accept a Client ID as `client-id`; this
workflow passes `app-id: ${{ vars.APP_ID }}`.)

### 3. Repository settings: auto-merge and branch cleanup

Auto-merge and branch deletion must be enabled on the repository (both are **now enabled** on
this repository, along with Issues):

```sh
gh repo edit OWNER/REPO --enable-auto-merge --delete-branch-on-merge
```

Or in the UI: Settings → General → Pull requests → **Allow auto-merge** and **Automatically
delete head branches**. `guard` fails loudly (once the sync is configured) when
`allow_auto_merge` is not `true`, because `publish` relies on `gh pr merge --auto --squash`.

### 4. Protect `main` and require the CI checks

Run this once (replace `OWNER/REPO`). It requires a pull request, **zero approvals**, and the
four required status checks. `bypass_actors` grants the **Repository admin** role (`actor_id` 5)
bypass so a human maintainer can push human-owned changes (`scripts/`, workflows,
`cases.jsonl` re-records) directly to `main` — each bypass is recorded in GitHub's rule-suite
insights. The GitHub App is **not** in `bypass_actors`, so the bot can never push directly or
skip a check:

- `policy-diff` (reported by `.github/workflows/policy.yml` on `pull_request_target`)
- `gate (ubuntu-24.04)` (from `.github/workflows/ci.yml`)
- `sync-cases` (from `.github/workflows/ci.yml`)
- `mutation-selftest` (from `.github/workflows/ci.yml`)

There is no hosted macOS job: GitHub's macOS arm64 pool repeatedly failed to acquire runners
(zero steps executed) and the `macos-14` label is unsupported, so the macOS gate is run locally
on an arm64 Mac. Treat a passing local macOS gate as the macOS evidence; do not add a hosted
macOS check to the ruleset until a runner label demonstrably acquires.

```sh
gh api repos/OWNER/REPO/rulesets --method POST --input - <<'JSON'
{
  "name": "main-protection",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [
    { "actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always" }
  ],
  "conditions": {
    "ref_name": { "include": ["refs/heads/main"], "exclude": [] }
  },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    {
      "type": "pull_request",
      "parameters": {
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_approving_review_count": 0,
        "required_review_thread_resolution": true
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [
          { "context": "policy-diff" },
          { "context": "gate (ubuntu-24.04)" },
          { "context": "sync-cases" },
          { "context": "mutation-selftest" }
        ]
      }
    }
  ]
}
JSON
```

The same ruleset can be created in Settings → Rules → Rulesets (target the `main` branch), with
those exact check names. `policy-diff` keeps the same context name but now reports from
`policy.yml` (`pull_request_target`); if you rename a job, update the ruleset too.

Why `"required_approving_review_count": 0`: the sync PR is opened by the GitHub App and
auto-merges (`gh pr merge --auto --squash`) as soon as the required checks pass. With one required
approval, auto-merge would wait forever unless someone approved, and the alternative — letting the
bot approve its own PR — is not allowed. Zero required approvals lets the bot's auto-merge land a
green PR, while human review stays possible before the checks finish. The backstop is the
`policy` job's fail-closed triage contract (non-empty triage ending with the exact final line
`No human decision needed.`, with no other mention of a human decision), the bot-mode policy check
(which narrows bot diffs to the skill mirrors plus the state bump and regular files only), the clean-checkout gates, the
mutation selftest, and publish's base/patch/tree verification. If you prefer mandatory human
review, set this back to `1` and stop relying on auto-merge (the PR will sit until a person
approves it).

### 5. Forks and schedules

- Enable Actions on the fork (Actions tab → **I understand my workflows, go ahead and enable
  them** if prompted). Some forks start with workflows disabled, and scheduled workflows only run
  on the default branch.
- Public repositories can have scheduled workflows disabled after 60 days of repository
  inactivity; the next push or a manual dispatch turns them back on. A manual
  `workflow_dispatch` always works when Actions is enabled.
- You do **not** need "Allow GitHub Actions to create and approve pull requests" when using the
  App token (and enabling it alone would not make the sync PR's CI run — see the security notes).

### 6. Smoke-test the setup

Unconfigured state fails loudly on manual dispatch (on purpose):

```sh
gh workflow run upstream-sync.yml --repo OWNER/REPO
gh run watch --repo OWNER/REPO
```

- If a variable or secret is missing, `guard` fails and the error lists the missing pieces.
- If upstream has no new commits past `reviewed_through`, `guard` notices "already reviewed
  through" and stops green.
- If `reviewed_through` is not an ancestor of upstream `main`, `guard` fails loudly (rewritten
  history).
- If auto-merge is disabled on the repository (and the sync is configured), `guard` fails loudly
  and names the setting to enable.
- If upstream is ahead and everything is configured, the run continues through `agent` →
  `policy` → `publish` and opens an `upstream-sync: <from7>..<chunk_end7>` PR on a
  `upstream-sync/<date>-<chunk_end7>-r<run_id>-a<run_attempt>` branch with auto-merge enabled
  (squash); it merges once the required checks pass.

Watch a run with `gh run list --workflow upstream-sync.yml --repo OWNER/REPO` and
`gh run watch --repo OWNER/REPO`. Read the PR body (triage + gate summary) and the run's
`upstream-sync` and `upstream-policy-evidence` artifacts. The PR merges on its own when the
required checks pass and the triage ended with `No human decision needed.`; if the triage needed a
human decision, was missing/empty, or the patch was empty, `policy` fails and **no PR is opened**
(triage is in the artifacts/logs). Reading the triage before the checks finish is still a good
idea; a human can close the PR or request changes at any time.

You can also exercise the checks locally: `bash scripts/check-pr-policy.sh origin/main`,
`bash scripts/check-pr-policy.sh --bot origin/main`, `python3 scripts/check_sync_cases.py
./everything-bleeds tools/sync/cases.jsonl`, and the gates from `AGENTS.md`.

## How to disable

- Pause everything (schedule and manual dispatch): `gh workflow disable upstream-sync.yml --repo
  OWNER/REPO` (UI: Actions → Upstream sync → `...` → **Disable workflow**). Re-enable with
  `gh workflow enable upstream-sync.yml`.
- Stop a run in progress: `gh run cancel <run-id> --repo OWNER/REPO` (or the UI).
- Or remove the `schedule:` block from `.github/workflows/upstream-sync.yml` in a human PR
  (workflows are outside the agent's allowlist).
- Rotating/removing `APP_PRIVATE_KEY` or the other configuration makes future scheduled runs
  no-op with a warning and future manual dispatches fail at `guard`.

## Cost notes

- `guard` runs alone when nothing is new, an `upstream-sync` PR is already open, or setup is
  incomplete: seconds of `ubuntu-24.04` time and no model calls.
- When there is something to do: up to 45 minutes of `ubuntu-24.04` for `agent` (plus a few
  minutes for `policy` and `publish`), one OpenCode model session over the commit range and repo,
  and one npm download of the pinned OpenCode CLI (~240 MB platform binary) plus the ~140 MB
  Blood archive. Gate and policy minutes are small by comparison.
- GitHub Actions minutes are free for public repositories; private repositories are billed at
  the plan's per-minute rate. Model usage is billed by your provider through `ANTHROPIC_API_KEY`.
- To cap spend, use a cheap model in `OPENCODE_MODEL`, disable the workflow, or keep the
  schedule at most weekly.
- A large backlog drains in chunks of up to 40 non-merge commits per run along the first-parent
  mainline: the first runs after enabling the workflow each spend one agent session on one chunk,
  and the watermark advances one chunk per merged auto-merge PR. Every `policy` run also spends
  the mutation selftest and example build (a few extra minutes of `ubuntu-24.04`).
- `policy-diff` runs from base code on every PR (`pull_request_target`) and takes seconds.

## State-file semantics

`.github/upstream-state.json`:

```json
{
  "reviewed_through": "c4ad38a26e3771751c878139c6ba3a62e093d43b",
  "upstream": "https://github.com/erkamyaman/rust-anything.git",
  "note": "HEAD verified 2026-12-29 during review; advance only via upstream-sync PRs"
}
```

- `reviewed_through` is the last upstream commit triaged (or recorded as reviewed). The guard
  compares it to the current upstream `main` commit; if they differ, it asserts
  `git merge-base --is-ancestor <reviewed_through> <upstream main>` and computes `chunk_end` as
  the furthest commit on upstream's **first-parent mainline** after `reviewed_through`
  (`git rev-list --first-parent --reverse <reviewed_through>..<upstream main>`) such that
  `git rev-list --count --no-merges <reviewed_through>..<candidate>` is at most 40. When the
  whole range has at most 40 non-merge commits, `chunk_end` is upstream `main`. A single
  mainline merge may bring in more than 40 non-merge commits at once: the cap is best effort per
  mainline step — if even the first mainline commit after `reviewed_through` exceeds 40
  non-merge commits, that commit is taken so progress is monotone and the loop never stalls, and
  such a chunk can exceed 40 non-merge commits. `chunk_end` always descends from
  `reviewed_through` and is strictly newer (no divergent-commit ping-pong, no empty range). The
  agent job recomputes the identical `chunk_end` and fails if it differs from the guard's; counts
  logged/used in the prompt match `git rev-list --count --no-merges <from>..<chunk_end>`. Later
  commits wait for later runs.
- `publish` advances `reviewed_through` to `chunk_end`, inside the same PR that carries the
  ported changes. The watermark moves only when that PR is merged (auto-merge when the required
  checks pass and the triage ends with `No human decision needed.`). The PR title and commit
  subject name the chunk `<from7>..<chunk_end7>`; the agent triages only that range. There is no
  state-only PR: an empty patch fails `policy` and a human decides.
- If `reviewed_through` is not an ancestor of upstream `main` (for example upstream rewrote
  history) or the state file is malformed, the guard (ancestor check at both guard and agent
  stages) and agent fail loudly. A human fixes the state file in a PR to a current upstream
  commit.
- Do not edit the state file by hand to fake progress: `policy` counts it as the allowed single
  state bump, and the agent prompt forbids touching it.

## Security notes

- **Least privilege by job.** Top-level `permissions: {}`. `guard` is read-only
  (`contents: read`, `pull-requests: read`). `agent` is `contents: read` only, checks out with
  `persist-credentials: false`, fetches upstream read-only and never merges it. `policy` is
  `contents: read` only and applies/commits the candidate patch only in its own checkout.
  `publish` is the only job with `contents: write` and `pull-requests: write`; it pushes a
  branch, opens the PR, and enables auto-merge (it never approves or merges directly, and never
  pushes `main`). `policy.yml`'s `policy-diff` runs on `pull_request_target` with `contents:
  read`, checks out the base sha and never checks out or executes PR-head code.
- **Publish writes with a GitHub App token, not `GITHUB_TOKEN`.** `actions/create-github-app-token`
  mints a token scoped to `contents: write` + `pull-requests: write` for this repository only;
  the App has no `workflows` or `issues` permission, so the token cannot modify
  `.github/workflows/**` and needs no labels. `GITHUB_TOKEN` is not used to push or open the PR.
- **Why not `GITHUB_TOKEN` for the PR?** Pull requests created by `GITHUB_TOKEN` do not trigger
  `pull_request` workflow runs (GitHub suppresses them to prevent workflow recursion). If the
  sync PR were opened with `GITHUB_TOKEN`, the CI jobs (`policy-diff` from `policy.yml`, matrix
  `gate`, `sync-cases`, `mutation-selftest`) would never run on it. Pushing
  the branch and opening the PR as the GitHub App causes the normal `pull_request` and
  `pull_request_target` CI to run, and the `main` ruleset requires those checks before merge.
  Enabling "Allow GitHub Actions to create and approve pull requests" is therefore not needed
  and is not recommended as a substitute.
- **Why `pull_request_target` for `policy-diff`.** The policy check must run the base revision's
  code; a PR that edits `scripts/check-pr-policy.sh` or `.github/workflows/ci.yml` could otherwise
  spoof its own gate. `policy.yml` checks out `github.event.pull_request.base.sha`, fetches the
  PR head read-only by explicit sha into `refs/remotes/pr/head`, and runs base
  `scripts/check-pr-policy.sh <base sha> <head sha>`. Never add a step that checks out, sources
  or executes anything from the PR head in that workflow.
- **Prompt-injection containment.** Upstream content is untrusted input. The prompt is a fixed
  repository file and is **human-only**: `.github/upstream-prompt.md` was removed from the policy
  allowlist and is explicitly rejected on every PR (human or bot), so neither a PR nor the agent
  can rewrite its own instructions. Upstream text is never spliced into a shell command; the
  prompt is read into a file, passed as one quoted argument to `opencode run`, and the agent has
  no GitHub write token. Every change it makes is inspected by the separate `policy` job (bot-mode
  policy check + base-commit check + triage contract + clean-checkout gates + mutation selftest)
  before `publish` may run; `publish` re-verifies the base commit (`origin/main`), the patch
  sha256 and the committed tree hash against policy's evidence. The PR auto-merges only with
  green required checks and a triage that ends with `No human decision needed.`, and a human can
  still review or close it before the checks finish.
- **Secrets exposure.** `ANTHROPIC_API_KEY` and `APP_PRIVATE_KEY` are exposed only to the steps
  that need them (`guard` checks presence only; `agent` gets the model key; `publish` mints the
  App token). `APP_PRIVATE_KEY` is not passed to the agent job or its model session. The agent
  log artifact (`opencode-agent.jsonl`) and the patch artifact are retained for 14 days and may
  contain repository content; treat them as you would the repository.
- **Pinned supply chain.** Blood 0.0.30 comes from its GitHub Release with pinned SHA-256
  verification, OpenCode CLI is pinned to `@opencode/cli@2.7.0`, GitHub Actions are pinned to
  commit SHAs, and the OpenCode prompt file is the one in this repository.
