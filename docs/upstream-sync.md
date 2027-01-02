# Upstream sync (optional scheduled agent)

`everything-bleeds` can watch [erkamyaman/rust-anything](https://github.com/erkamyaman/rust-anything)
weekly, triage the next **chunk** of new commits (at most 40 non-merge commits per run), port
Blood-relevant behavior behind the repository's own policy and gates, and open **one pull request
with auto-merge enabled**: the PR merges (squash) once the required CI checks pass. The agent never
pushes to `main` and never merges directly, and the policy job refuses auto-merge whenever the
triage asks for a human decision; a person can still read the triage and intervene before the
checks finish.

- Workflow: `.github/workflows/upstream-sync.yml`
- Prompt: `.github/upstream-prompt.md`
- Watermark: `.github/upstream-state.json`
- Policy + gates: `scripts/check-pr-policy.sh`, `scripts/check_sync_cases.py`, `everything-bleeds gate`
- CI that runs on the opened PR: `.github/workflows/ci.yml`

It is **off until a human completes the one-time setup below**. Unconfigured scheduled runs are a
no-op that ends with a warning; a manual dispatch fails loudly and names the missing pieces.

## How it runs

```text
schedule (Mon 06:23 UTC) or workflow_dispatch
        |
        v
+---------------- guard (read-only) ------------------------------------------+
| open PR labelled/branched upstream-sync ? -> notice, stop success           |
| read .github/upstream-state.json reviewed_through                           |
| read upstream main sha (gh api repos/erkamyaman/rust-anything/commits/main) |
| equal ? -> notice, stop success                                             |
| fetch upstream main read-only; chunk_end = 40th non-merge commit after      |
|   reviewed_through, or upstream main when fewer remain (logs chunk size)    |
| missing vars/secrets ? scheduled: warning + stop success                    |
|                        workflow_dispatch: fail naming what is missing       |
+-----------------------------------------------------------------------------+
        | proceed=true
        v
+---------------- agent (contents: read, 45m timeout) ------------------------+
| checkout fetch-depth 0, persist-credentials: false                          |
| git fetch upstream main -> refs/remotes/upstream/main (read-only, never     |
|   merged); assert fetched == guard upstream sha and recompute chunk_end;    |
|   list commits reviewed_through..chunk_end                                  |
| install Blood 0.0.26 (SHA-256 pinned)                                       |
| setup-node + npm install -g @opencode/cli@2.7.0                             |
| opencode run --standalone --auto --archived --format json                   |
|   --model "$OPENCODE_MODEL" "$PROMPT"                                       |
|   PROMPT from .github/upstream-prompt.md; {{FROM_SHA}}=reviewed_through,    |
|   {{UPSTREAM_SHA}}=chunk_end (so the agent only triages the chunk)          |
| collect patch (git add -A; git diff --cached --binary, triage excluded),    |
|   upstream-triage.md, opencode-agent.jsonl, upstream-commits.txt            |
| upload artifact: upstream-sync                                              |
+-----------------------------------------------------------------------------+
        | agent success
        v
+---------------- policy (contents: read) ------------------------------------+
| clean checkout of default branch (full history)                             |
| fail if upstream-triage.md asks for a human decision (line matching         |
|   /human decision/i other than "No human decision needed.")                 |
| apply agent patch + bump state file reviewed_through to chunk_end on a      |
|   candidate commit                                                          |
| bash scripts/check-pr-policy.sh origin/main                                 |
| install Blood; blood build -o everything-bleeds .                           |
| ./everything-bleeds verify                                                  |
| ./everything-bleeds gate --allow-no-cases .                                 |
| ./everything-bleeds gate examples/hello                                     |
| blood build in examples/hello                                               |
| python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl |
| mutation selftest (unclamped page_window in a scratch copy must fail gate   |
|   on case 04; same checks as ci.yml mutation-selftest)                      |
| upload artifact: upstream-policy-evidence (policy.txt, gates.txt,           |
|   mutation-selftest.txt, gate-summary.md, agent patch/triage/log/commits)   |
+-----------------------------------------------------------------------------+
        | policy success
        v
+---------------- publish (contents: write, pull-requests: write) ------------+
| clean checkout of default branch, persist-credentials: false                |
| mint GitHub App token: contents write + pull-requests write (no workflows)  |
| apply agent patch, remove upstream-triage.md, bump reviewed_through to      |
|   chunk_end, commit on upstream-sync/<yyyy-mm-dd>-<chunk_end shortsha>      |
| push branch with the App token                                              |
| gh label create upstream-sync --force                                       |
| gh pr create --base main --title "upstream-sync: <from>..<chunk_end>"       |
|   body = auto-merge note + triage + gate summary, label upstream-sync       |
| gh pr merge <pr_url> --auto --squash (App token; never self-approves)       |
+-----------------------------------------------------------------------------+
```

If the agent makes no code changes, the patch is empty and the PR is state-only (it advances
`reviewed_through` to the chunk end). If `main` moved during the run so the state file no longer
matches the guard's watermark, policy/publish fail instead of overwriting. The watermark advances
only to the chunk end and only when the PR merges: commits after the chunk stay untriaged until
the next run picks them up.

**Backlog at introduction.** At the time this chunked loop was added, upstream was 542 commits
ahead of `c4ad38a` (337 non-merge); only 3 were portable into the skill and were landed by hand.
Chunks drain the rest over successive weekly runs (at most 40 non-merge commits each), each
re-confirming the already-ported ones as `already-covered`. Do **not** re-baseline
`reviewed_through` to upstream HEAD to skip the backlog: that choice was rejected.

## Guardrails

- **One PR at a time.** The guard stops (success) when an open PR has the `upstream-sync` label
  or an `upstream-sync/` head branch. `concurrency: upstream-sync` with
  `cancel-in-progress: false` prevents overlapping runs.
- **Auto-merge after green, never direct push.** The agent job has `contents: read` and
  `persist-credentials: false`; it cannot push. Only `publish` can write, and it pushes only a
  new `upstream-sync/<date>-<shortsha>` branch, opens a PR and runs `gh pr merge --auto --squash`
  with the App token. Nothing pushes `main`; a branch ruleset (below) enforces PR-only merges and
  the required CI checks on `main`. The bot never self-approves (no approval review is created).
- **Chunked state advance.** `guard` bounds each run to at most 40 non-merge commits and
  `policy`/`publish` advance `reviewed_through` only to that chunk's end SHA; the watermark moves
  only when the auto-merge PR merges. A chunk whose agent changes exceed 30 files or 1500 lines
  fails `policy` as before (the agent must prioritize, skip the excess with a reason, or flag a
  human decision). The 45-minute agent timeout is unchanged.
- **Triage human-decision guard.** Auto-merge is only safe if the triage never hides a decision
  that belongs to a person. `policy` fails when any triage line matches `/human decision/i`
  other than the exact line `No human decision needed.` (so the required "no human decision
  needed" statement passes, while `## Human decision`, "Needs human decision" and similar
  markers fail). The prompt requires `## Human decision` only when a decision is needed.
  This guard is the backstop for dropping the required human approval on `main`.
- **No edits to ground truth or harness.** The prompt forbids touching `**/cases.jsonl`,
  `**/original/**`, `.github/workflows/**`, `.github/actions/**`, `scripts/**`, `AGENTS.md` and
  `.github/upstream-state.json`; `scripts/check-pr-policy.sh` enforces it independently and also
  limits changes to the allowlist (`src/**`, `skills/**`, `plugin/**`, `directory/**`,
  `docs/**`, `examples/**`, `tests/**`, `.github/upstream-state.json`,
  `.github/upstream-prompt.md`, `README.md`, `LICENSE-MIT`) and to at most 30 files and 1500
  changed lines. The state file is allowed only as the single bump and still counts toward the
  limits.
- **Gates are re-run on a clean checkout.** The `policy` job applies the patch to a fresh
  checkout of the default branch and runs `verify`, both gates, the `examples/hello` build, the
  sync-case replay, and the mutation selftest (the same unclamped-`page_window` check as CI's
  `mutation-selftest`); the `publish` job cannot start unless `policy` succeeds.
- **Untrusted upstream text.** Upstream commits and files are fetched read-only and read as data.
  The prompt is a fixed file in this repository, is passed as a quoted argument (never
  interpolated into `eval` or a shell string with upstream text), and the agent has no write
  token. Upstream can still try prompt injection in commit messages/files: the policy check,
  clean-checkout gates, mutation selftest and triage human-decision guard are the backstop; a
  human can still review or close the PR before checks finish.
- **Pinned toolchain.** Blood 0.0.26 is downloaded from its release and checked against the
  pinned SHA-256 (also cross-checked against the release's `SHA256SUMS.txt`); the OpenCode CLI
  is pinned to `@opencode/cli@2.7.0`; GitHub Actions are pinned to commit SHAs.
- **Never loosen a verdict.** The prompt tells the agent to stop rather than weaken a test or
  edit a recording; a deliberate behavior change is written up in the triage as "Needs human
  decision" and left unedited for a person to re-record.

## One-time human setup

You need admin on the repository (or fork) and `gh` authenticated (`gh auth login`). The setup
below is for `OWNER/REPO` (the fork or repository that should run the sync).

### 1. Create and install a GitHub App

1. GitHub → Settings → Developer settings → GitHub Apps → **New GitHub App**.
2. Name and homepage URL: anything (the homepage is not used).
3. **Webhook**: uncheck **Active** (no webhook is needed).
4. **Repository permissions**:
   - **Contents: Read and write** (push the branch)
   - **Pull requests: Read and write** (open the PR, set the label, enable auto-merge)
   - Metadata: Read-only (granted automatically)
   - Leave **Workflows: No access** (do **not** grant it; the sync never edits workflows).
5. **Where can this GitHub App be installed?**: Only on this account.
6. **Create GitHub App**. Note the **App ID** on the app's settings page. Under
   **Private keys**, click **Generate a private key** and save the `.pem` file.
7. **Install App** → choose the account → **Only select repositories** → pick `OWNER/REPO`.
   (If you later change the App permissions, accept the new permission request on the installation.)

The workflow mints short-lived installation tokens in the `publish` job only, requesting only
`contents: write` and `pull-requests: write`; the app itself should also lack the workflows
permission.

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

### 3. Create the label (optional)

`publish` runs `gh label create upstream-sync --force`; to create it ahead of time:

```sh
gh label create upstream-sync --repo OWNER/REPO --force --color 0e8a16 \
  --description "Agent-generated upstream sync PR; auto-merges when required checks pass"
```

### 4. Protect `main` and require the CI checks

Run this once (replace `OWNER/REPO`). It requires a pull request, **zero approvals**, and the
four CI jobs from `.github/workflows/ci.yml` as required status checks:

- `policy-diff`
- `gate (ubuntu-24.04)`
- `sync-cases`
- `mutation-selftest`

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

Why `"required_approving_review_count": 0`: the sync PR is opened by the GitHub App and
auto-merges (`gh pr merge --auto --squash`) as soon as the required checks pass. With one required
approval, auto-merge would wait forever unless someone approved, and the alternative — letting the
bot approve its own PR — is not allowed. Zero required approvals lets the bot's auto-merge land a
green PR, while human review stays possible before the checks finish. The backstop is the
`policy` job's triage human-decision guard (any triage line matching `/human decision/i` other
than `No human decision needed.` fails the run before `publish`), plus the policy check and
clean-checkout gates. If you prefer mandatory human review, set this back to `1` and stop relying
on auto-merge (the PR will sit until a person approves it).

The same ruleset can be created in Settings → Rules → Rulesets (target the `main` branch), with
those exact check names. The job names come from the `name:` fields in `ci.yml`; if you rename a
job, update the ruleset too.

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
- If upstream is ahead and everything is configured, the run continues through `agent` →
  `policy` → `publish` and opens an `upstream-sync: <from7>..<chunk_end7>` PR labelled
  `upstream-sync` with auto-merge enabled (squash); it merges once the required checks pass.

Watch a run with `gh run list --workflow upstream-sync.yml --repo OWNER/REPO` and
`gh run watch --repo OWNER/REPO`. Read the PR body (triage + gate summary) and the run's
`upstream-sync` and `upstream-policy-evidence` artifacts. The PR merges on its own when the
required checks pass and the triage said `No human decision needed.`; if the triage asked for a
human decision, `policy` fails and no PR is published. Reading the triage before the checks
finish is still a good idea; a human can close the PR or request changes at any time.

You can also exercise the checks locally: `bash scripts/check-pr-policy.sh origin/main`,
`python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl`, and the gates
from `AGENTS.md`.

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
- A large backlog drains in chunks of at most 40 non-merge commits per run: the first runs after
  enabling the workflow each spend one agent session on one chunk, and the watermark advances one
  chunk per merged auto-merge PR. Every `policy` run now also spends the mutation selftest and
  example build (a few extra minutes of `ubuntu-24.04`).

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
  compares it to the current upstream `main` commit; if they differ, the chunk to triage is
  `reviewed_through..chunk_end`, where `chunk_end` is the 40th non-merge commit after
  `reviewed_through` (or upstream `main` when fewer remain). Later commits wait for later runs.
- `publish` advances `reviewed_through` to `chunk_end`, inside the same PR that carries the
  ported changes (or a state-only PR when the agent changed no code). The watermark moves only
  when that PR is merged (auto-merge when the required checks pass). The PR title and commit
  subject name the chunk `<from7>..<chunk_end7>`; the agent triages only that range.
- If `reviewed_through` is not an ancestor of upstream `main` (for example upstream rewrote
  history) or the state file is malformed, the guard or agent fails loudly. A human fixes the
  state file in a PR to a current upstream commit.
- Do not edit the state file by hand to fake progress: `policy` counts it as the allowed single
  state bump, and the agent prompt forbids touching it.

## Security notes

- **Least privilege by job.** Top-level `permissions: {}`. `guard` is read-only
  (`contents: read`, `pull-requests: read`). `agent` is `contents: read` only, checks out with
  `persist-credentials: false`, fetches upstream read-only and never merges it. `policy` is
  `contents: read` only and applies/commits the candidate patch only in its own checkout.
  `publish` is the only job with `contents: write` and `pull-requests: write`; it pushes a
  branch, opens the PR, and enables auto-merge (it never approves or merges directly, and never
  pushes `main`).
- **Publish writes with a GitHub App token, not `GITHUB_TOKEN`.** `actions/create-github-app-token`
  mints a token scoped to `contents: write` + `pull-requests: write` for this repository only;
  the App has no `workflows` permission, so the token cannot modify `.github/workflows/**`.
  `GITHUB_TOKEN` is not used to push or open the PR.
- **Why not `GITHUB_TOKEN` for the PR?** Pull requests created by `GITHUB_TOKEN` do not trigger
  `pull_request` workflow runs (GitHub suppresses them to prevent workflow recursion). If the
  sync PR were opened with `GITHUB_TOKEN`, the CI job (`policy-diff`, matrix `gate`,
  `sync-cases`, `mutation-selftest`) would never run on it. Pushing the branch and opening the
  PR as the GitHub App causes the normal `pull_request` CI to run, and the `main` ruleset
  requires those checks before merge. Enabling "Allow GitHub Actions to create and approve pull
  requests" is therefore not needed and is not recommended as a substitute.
- **Prompt-injection containment.** Upstream content is untrusted input. The prompt is a fixed
  repository file (changes to `.github/upstream-prompt.md` require a normal human PR because
  workflows and policy are human-owned; it is in the allowlist only for clarity). Upstream text is
  never spliced into a shell command; the prompt is read into a file, passed as one quoted
  argument to `opencode run`, and the agent has no GitHub write token. Every change it makes is
  inspected by the separate `policy` job (policy + clean-checkout gates + mutation selftest +
  triage human-decision guard) before `publish` may run; the PR auto-merges only with green
  required checks and a triage that asks for no human decision, and a human can still review or
  close it before the checks finish.
- **Secrets exposure.** `ANTHROPIC_API_KEY` and `APP_PRIVATE_KEY` are exposed only to the steps
  that need them (`guard` checks presence only; `agent` gets the model key; `publish` mints the
  App token). `APP_PRIVATE_KEY` is not passed to the agent job or its model session. The agent
  log artifact (`opencode-agent.jsonl`) and the patch artifact are retained for 14 days and may
  contain repository content; treat them as you would the repository.
- **Pinned supply chain.** Blood 0.0.26 comes from its GitHub Release with pinned SHA-256
  verification, OpenCode CLI is pinned to `@opencode/cli@2.7.0`, GitHub Actions are pinned to
  commit SHAs, and the OpenCode prompt file is the one in this repository.
