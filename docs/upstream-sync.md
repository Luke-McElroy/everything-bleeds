# Upstream sync (optional scheduled agent)

`everything-bleeds` can watch [erkamyaman/rust-anything](https://github.com/erkamyaman/rust-anything)
weekly, triage new commits, port Blood-relevant behavior behind the repository's own policy and
gates, and open **one pull request for human review**. The agent never pushes to `main` and never
merges; a person reads the triage and merges (or closes) the PR.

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
| missing vars/secrets ? scheduled: warning + stop success                    |
|                        workflow_dispatch: fail naming what is missing       |
+-----------------------------------------------------------------------------+
        | proceed=true
        v
+---------------- agent (contents: read, 45m timeout) ------------------------+
| checkout fetch-depth 0, persist-credentials: false                          |
| git fetch upstream main -> refs/remotes/upstream/main (read-only, never     |
|   merged); list commits reviewed_through..upstream/main                     |
| install Blood 0.0.26 (SHA-256 pinned)                                       |
| setup-node + npm install -g @opencode/cli@2.7.0                             |
| opencode run --standalone --auto --archived --format json                   |
|   --model "$OPENCODE_MODEL" "$PROMPT"                                       |
|   PROMPT read from .github/upstream-prompt.md, placeholders substituted     |
| collect patch (git add -A; git diff --cached --binary, triage excluded),    |
|   upstream-triage.md, opencode-agent.jsonl, upstream-commits.txt            |
| upload artifact: upstream-sync                                              |
+-----------------------------------------------------------------------------+
        | agent success
        v
+---------------- policy (contents: read) ------------------------------------+
| clean checkout of default branch (full history)                             |
| apply agent patch + bump state file to upstream sha on a candidate commit   |
| bash scripts/check-pr-policy.sh origin/main                                 |
| install Blood; blood build -o everything-bleeds .                           |
| ./everything-bleeds verify                                                  |
| ./everything-bleeds gate --allow-no-cases .                                 |
| ./everything-bleeds gate examples/hello                                     |
| python3 scripts/check_sync_cases.py ./everything-bleeds tools/sync/cases.jsonl |
| upload artifact: upstream-policy-evidence (policy.txt, gates.txt,           |
|   gate-summary.md, agent patch/triage/log/commits)                           |
+-----------------------------------------------------------------------------+
        | policy success
        v
+---------------- publish (contents: write, pull-requests: write) ------------+
| clean checkout of default branch, persist-credentials: false                |
| mint GitHub App token: contents write + pull-requests write (no workflows)  |
| apply agent patch, remove upstream-triage.md, bump reviewed_through to      |
|   upstream sha, commit on upstream-sync/<yyyy-mm-dd>-<shortsha>             |
| push branch with the App token                                              |
| gh label create upstream-sync --force                                       |
| gh pr create --base main --title "upstream-sync: <from>..<to>"              |
|   body = review warning + triage + gate summary, label upstream-sync        |
+-----------------------------------------------------------------------------+
```

If the agent makes no code changes, the patch is empty and the PR is state-only (it advances
`reviewed_through`). If `main` moved during the run so the state file no longer matches the
guard's watermark, policy/publish fail instead of overwriting.

## Guardrails

- **One PR at a time.** The guard stops (success) when an open PR has the `upstream-sync` label
  or an `upstream-sync/` head branch. `concurrency: upstream-sync` with
  `cancel-in-progress: false` prevents overlapping runs.
- **Human-only merge and push to main.** The agent job has `contents: read` and
  `persist-credentials: false`; it cannot push. Only `publish` can write, and it pushes only a
  new `upstream-sync/<date>-<shortsha>` branch and opens a PR. It never pushes `main` and never
  merges. A branch ruleset (below) enforces PR-only merges on `main`.
- **No edits to ground truth or harness.** The prompt forbids touching `**/cases.jsonl`,
  `**/original/**`, `.github/workflows/**`, `.github/actions/**`, `scripts/**`, `AGENTS.md` and
  `.github/upstream-state.json`; `scripts/check-pr-policy.sh` enforces it independently and also
  limits changes to the allowlist (`src/**`, `skills/**`, `plugin/**`, `directory/**`,
  `docs/**`, `examples/**`, `tests/**`, `.github/upstream-state.json`,
  `.github/upstream-prompt.md`, `README.md`, `LICENSE-MIT`) and to at most 30 files and 1500
  changed lines. The state file is allowed only as the single bump and still counts toward the
  limits.
- **Gates are re-run on a clean checkout.** The `policy` job applies the patch to a fresh
  checkout of the default branch and runs `verify`, both gates and the sync-case replay; the
  `publish` job cannot start unless `policy` succeeds.
- **Untrusted upstream text.** Upstream commits and files are fetched read-only and read as data.
  The prompt is a fixed file in this repository, is passed as a quoted argument (never
  interpolated into `eval` or a shell string with upstream text), and the agent has no write
  token. Upstream can still try prompt injection in commit messages/files: the policy check,
  clean-checkout gates and human review are the backstop.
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
   - **Pull requests: Read and write** (open the PR, set the label)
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
  --description "Agent-generated upstream sync PR; requires human review"
```

### 4. Protect `main` and require the CI checks

Run this once (replace `OWNER/REPO`). It requires a pull request, one approval, and the four CI
jobs from `.github/workflows/ci.yml` as required status checks:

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
        "required_approving_review_count": 1,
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
  `policy` → `publish` and opens an `upstream-sync: <from7>..<to7>` PR labelled `upstream-sync`.

Watch a run with `gh run list --workflow upstream-sync.yml --repo OWNER/REPO` and
`gh run watch --repo OWNER/REPO`. Read the PR body (triage + gate summary) and the run's
`upstream-sync` and `upstream-policy-evidence` artifacts before deciding. **Do not merge the PR
without reading the triage.**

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

## State-file semantics

`.github/upstream-state.json`:

```json
{
  "reviewed_through": "c4ad38a26e3771751c878139c6ba3a62e093d43b",
  "upstream": "https://github.com/erkamyaman/rust-anything.git",
  "note": "HEAD verified 2026-12-29 during review; advance only via upstream-sync PRs"
}
```

- `reviewed_through` is the last upstream commit a human reviewed (or that was recorded as
  reviewed). The guard compares it to the current upstream `main` commit; if they differ, the
  range to triage is `reviewed_through..upstream/main`.
- `publish` advances `reviewed_through` to the upstream head sha the guard observed, inside the
  same PR that carries the ported changes (or a state-only PR when the agent changed no code).
  The watermark moves only when that PR is merged.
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
  `publish` is the only job with `contents: write` and `pull-requests: write`.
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
  inspected by the separate `policy` job (policy + clean-checkout gates) before `publish` may
  run, and a human must read the triage before merging.
- **Secrets exposure.** `ANTHROPIC_API_KEY` and `APP_PRIVATE_KEY` are exposed only to the steps
  that need them (`guard` checks presence only; `agent` gets the model key; `publish` mints the
  App token). `APP_PRIVATE_KEY` is not passed to the agent job or its model session. The agent
  log artifact (`opencode-agent.jsonl`) and the patch artifact are retained for 14 days and may
  contain repository content; treat them as you would the repository.
- **Pinned supply chain.** Blood 0.0.26 comes from its GitHub Release with pinned SHA-256
  verification, OpenCode CLI is pinned to `@opencode/cli@2.7.0`, GitHub Actions are pinned to
  commit SHAs, and the OpenCode prompt file is the one in this repository.
