# A new app in Blood, spec first

There is no original to record, so the user's approved cases are the ground truth. You write the
cases and the code; only the user approves cases. The verdict is `blood test` for the case tests,
`spec/replay.sh` for the built executable, and `blood check` plus `blood lint` on the package:
run it after each change, and do not tell the user the app works until it passes.

## 1. Start it

```sh
blood new <dir> --name <bin>
mkdir -p <dir>/spec/cases
```

```text
<dir>/
  package.blood, src/main.blood   main fails every case until you write the app
  spec/SPEC.md                    what it does, what it does not, open questions
  spec/RULES.md                   corrections the user made, one line each
  spec/cases/<name>.json          one run: args, stdin, env, files_in, expect
  spec/approved.json              the case names and hashes the user approved
  spec/replay.sh                  committed harness: builds, runs every case, checks approval
```

`blood new` creates the package; everything under `spec/` is yours to add. Blood is pre-alpha: say
so in the report and tell the user when a feature they want is not supported yet.

## 2. Write the spec with the user

Ask, one question at a time, until `spec/SPEC.md` answers each of these: what goes in (arguments,
stdin, files), what comes out (stdout, stderr, files written), what happens on bad input (error
text, exit codes), and what is out of scope. Use the user's words. Every question they leave open
goes under `## Open questions` as `- [ ] the question`; when they answer, write `- [x] the
question: the answer`. The app is not done while one is open. Do not guess an answer and build on
it.

Keep a short plan in plain words (3 to 7 steps) and update it as you go.

## 3. Write the cases, then stop for approval

A case is one run of the app:

```json
// spec/cases/add-two.json
{
  "args": ["add", "2", "3"],
  "stdin": "",
  "env": {},
  "expect": { "status": 0, "stdout": "5\n", "stderr": "" },
  "note": "the user's first example"
}
```

- Files the app reads go in `spec/cases/<name>.in/`; files it must write go in
  `spec/cases/<name>.out/`. A side without an expectation is not compared.
- Start from the user's own examples, then the edges: no arguments, empty stdin, non-ASCII text
  (`İstanbul`, `straße`, emoji), large numbers, a missing file, a bad flag, a file it cannot write.
  One behavior per case. Case names are stable: renaming or deleting an approved case needs the
  user's approval, like editing one.
- `spec/replay.sh -- <executable>` runs every case in a clean temporary directory seeded from
  `<name>.in/`, feeds `stdin` and `env`, captures stdout, stderr and exit status, compares them to
  `expect` byte for byte (or the bar `SPEC.md` sets), compares `files_out`, prints each failing
  case's diff, and exits non-zero on any failure. A case whose file is missing from
  `spec/approved.json`, or whose hash no longer matches, is reported as **not approved** and is not
  done either. Keep it short bash; it is committed with the app. Build the app with `blood build`
  inside `<dir>` first and point the script at the executable path the build prints.
- Show the user every case (arguments, input, expected output and exit code) and ask them to
  approve it in their own words. No command approves a case for them. Only after they say yes,
  write `spec/approved.json`: `{"approved": {"add-two": "<sha256 of spec/cases/add-two.json>"}}`,
  computed with `shasum -a 256` or `sha256sum`. An edited case no longer matches its hash and counts
  as unapproved until the user approves it again. Never add an approval yourself, and never edit an
  approved case without showing the user first.
- **Wait for the approval before writing the app.**

## 4. Write the app until the verdict passes

```sh
cd <dir>
blood test                            # case tests and unit tests
blood check
blood lint
blood build                           # note the executable path it prints
spec/replay.sh -- <executable>        # every approved case, end to end
```

- Keep the app in two layers: `src/app.blood` holds the pure logic (takes the arguments and stdin,
  returns stdout, stderr and the exit status as data) and `src/main.blood` is a thin wrapper
  (`pub fn main() -> u8`) that reads arguments and stdin, writes them out and returns the status.
  The logic is then testable under `blood test`; `spec/replay.sh` proves the executable.
- One `test "case <name>: <note>"` per case in `src/app_tests.blood`, named after the case. Add
  Blood unit tests for the logic you reason about; the cases are the proof, the tests help you get
  there. `blood test` exits `2` on zero matches: a run that selected no test is a failure.
- The verdict: every approved case passes in `spec/replay.sh`, `blood test`, `blood check` and
  `blood lint` pass. Run it after each change and report its counts.
- A failing approved case means the code is wrong. Fix the code, never the case.
- If you think an approved case is wrong, show the user why. Only they change it: after an edit the
  case fails as unapproved until they approve it again. Deleting an approved case is the same.
- When the user corrects a behavior, write it in `spec/RULES.md`, add a case for it, and ask them
  to approve the case.
- When three changes to `src/` pass no new approved case, stop editing. Show the user what still
  fails and ask: they may know the rule you are missing.
- Add packages the way a port does: `std` first (check `blood map --sig`), then
  `blood pkg add <name>` for a well-known, maintained package; say which and why in the report.
  Check `blood show --docs <symbol>` before using an API; do not guess signatures.
- No FFI by default, and no traps in place of error returns: bad input gets the error the spec
  says, not a crash.

## 5. Report

Tell the user: what the app does now, the case counts (approved, passed, total) and the
`blood test`/`check`/`lint`/replay results, the packages you added and why, the open questions
answered, and anything a case could not check (timing, a network service, a terminal UI). Then wait
for their go-ahead before the next feature: each one starts again at step 2 with new cases.
