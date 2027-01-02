# Install and connect your agent

To use the Everything Bleeds skill and docs, there are two things to set up: the
[Blood](https://github.com/anomalyco/blood) toolchain, and the skill for your coding agent. There
is no npm package and no MCP server. The repository also ships a small Blood CLI,
`everything-bleeds`, built from the root package. It is optional: build it once and put it on
`PATH` to get the checker commands (`record`, `coverage`, `diff-cases`, `gate`) in any repository
you are porting, and to run this repository's own `sync`/`verify` (see
[Building the tool](#building-the-tool)). Back to the [README](../README.md).

## Install Blood

Blood is pre-alpha. Its install notes, archives and platforms are the source of truth:
[Releases](https://github.com/anomalyco/blood/releases). The steps below follow the Blood
skill shipped with the toolchain.

**Needs:** macOS 15+ on arm64, Linux on x86-64-v3, or Linux on arm64; Clang 16+ for compiling
Blood code (set `$BLOOD_CC` if it is not on `PATH`). Intel macOS is cross-compile only.
Windows is experimental.

### Recommended: the pinned manual install

This is the Blood skill's pinned manual install for `v0.0.30`. It downloads the archive for your
host from [the v0.0.30 release](https://github.com/anomalyco/blood/releases/tag/v0.0.30), verifies
it against the release's `SHA256SUMS.txt`, and publishes `blood` and its precompiled `std-store`
side by side under `~/.blood/toolchains/v0.0.30` (the layout `blood update` and `blood toolchain`
manage):

```sh
(
  set -eu
  ver=0.0.30
  case "$(uname -sm)" in
    "Darwin arm64") host=macos-arm64 ;;
    "Linux x86_64") host=linux-x86_64 ;;
    "Linux aarch64") host=linux-arm64 ;;
    *) echo "no prebuilt blood $ver for $(uname -sm)" >&2; exit 1 ;;
  esac
  tmp=$(mktemp -d) || exit 1
  trap 'rm -rf "$tmp"' EXIT
  archive="blood-$ver-$host.tar.gz"
  base="https://github.com/anomalyco/blood/releases/download/v$ver"
  curl -fsSL "$base/$archive" -o "$tmp/$archive" || exit 1
  curl -fsSL "$base/SHA256SUMS.txt" -o "$tmp/SHA256SUMS.txt" || exit 1
  (
    cd -- "$tmp" || exit 1
    grep "  $archive\$" SHA256SUMS.txt > archive.sha256 || exit 1
    if command -v sha256sum >/dev/null; then sha256sum -c archive.sha256 || exit 1
    else shasum -a 256 -c archive.sha256 || exit 1; fi
  ) || exit 1
  mkdir -m 0755 "$tmp/install" || exit 1
  tar -xzf "$tmp/$archive" -C "$tmp/install" || exit 1
  if [ ! -x "$tmp/install/blood" ] || [ ! -s "$tmp/install/std-store/sysroot.k2" ]; then
    echo "expected blood and its standard library at the archive root" >&2; exit 1
  fi
  mkdir -p "$HOME/.blood/toolchains" "$HOME/.blood/bin" || exit 1
  rm -rf "$HOME/.blood/toolchains/v$ver" || exit 1
  mv "$tmp/install" "$HOME/.blood/toolchains/v$ver" || exit 1
  ln -sfn "toolchains/v$ver" "$HOME/.blood/default"
  ln -sfn "../default/blood" "$HOME/.blood/bin/blood"
  [ ! -f "$HOME/.blood/toolchains/v$ver/blood-dev" ] || ln -sfn "../default/blood-dev" "$HOME/.blood/bin/blood-dev"
)
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

Put the `export PATH` line in your shell profile. Update later with `blood update`
(`blood update --check` only checks).

On Windows 10/11 x86-64-v3 (experimental), use
`https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.ps1` in PowerShell
5.1 or 7 after checking Releases for a Windows ZIP, or follow `docs/windows-bootstrap.md` in the
Blood repository.

### Manual archive install

Each release also ships one archive per host plus `SHA256SUMS.txt`. Download the archive for
your host (`macos-arm64`, `linux-x86_64`, `linux-arm64`), verify it against `SHA256SUMS.txt`,
and unpack `blood` and `std-store/` together into one folder you add to `PATH`. The two must
stay side by side. Full commands are in the Blood skill (`Install` section) and the Blood
repository's `tools/install/`.

### Check the toolchain

```sh
blood --version
blood new app && cd app && blood test
blood guide
```

`blood guide` prints Blood's own overview: a minimal package, core laws, workflow and verbs.
`blood guide list` shows the topics (`std`, `language`, `effects`, `testing`, `perf`,
`packages`, ...). `blood guide std` is the compact signature card the skill's examples follow.

## Connect your agent

An agent needs the skill in [`skills/everything-bleeds/`](../skills/everything-bleeds) and a
shell where `blood` works. Nothing else is registered: there is no MCP server to configure.

### The skill with the skills CLI

The [skills CLI](https://github.com/vercel-labs/skills) finds the skill in this repository's
`skills/` folder and copies the whole folder, `languages/` included:

```sh
npx skills add Luke-McElroy/everything-bleeds                    # into this project, for the agents it detects
npx skills add Luke-McElroy/everything-bleeds -g -a claude-code  # into ~/.claude/skills/, for one agent
```

### Claude Code and Codex plugins

The repository is a Claude Code plugin marketplace (`.claude-plugin/marketplace.json`) and a
Codex plugin marketplace (`.agents/plugins/marketplace.json`). The plugin carries the skill:

```sh
claude plugin marketplace add Luke-McElroy/everything-bleeds
claude plugin install everything-bleeds@everything-bleeds
```

```sh
codex plugin marketplace add Luke-McElroy/everything-bleeds
codex plugin add everything-bleeds@everything-bleeds
```

### Or copy the folder yourself

Copy [`skills/everything-bleeds/`](../skills/everything-bleeds) as a whole folder named
`everything-bleeds` into a folder your agent reads. One copy in `~/.agents/skills/` reaches
Codex, Cursor, GitHub Copilot, Gemini CLI and OpenCode.

| Agent | Your home folder | A project |
| --- | --- | --- |
| Claude Code | `~/.claude/skills/` | `.claude/skills/` |
| Codex | `~/.agents/skills/` | `.agents/skills/` |
| Cursor | `~/.cursor/skills/`, `~/.agents/skills/` | `.cursor/skills/`, `.agents/skills/` |
| GitHub Copilot | `~/.copilot/skills/`, `~/.agents/skills/` | `.github/skills/`, `.claude/skills/`, `.agents/skills/` |
| Gemini CLI | `~/.gemini/skills/`, `~/.agents/skills/` | `.gemini/skills/`, `.agents/skills/` |
| OpenCode | `~/.config/opencode/skills/`, `~/.claude/skills/`, `~/.agents/skills/` | `.opencode/skills/`, `.claude/skills/`, `.agents/skills/` |

The folder names are the ones listed in rust-anything's install docs, checked 2026-11-27. The
skills CLI route comes from that tool's documentation, not from a run here.

Sessions that start from a fresh container (cloud agents) need Blood installed in the
environment's setup script; a skill folder alone is not enough.

## Check it works

In your agent, open a copy of `examples/hello` and ask it to port `pageWindow` with
Everything Bleeds, or run the example yourself first (the
[working example](how-it-works.md#working-example) has the commands). The skill is working when
the agent:

1. reads `original/`, `cases.jsonl` and `examples/hello/TASK.md` before editing anything;
2. edits only the Blood files (`src/pages.blood`, `src/pages_tests.blood`) — not `cases.jsonl`
   and not `original/`;
3. finishes by running `everything-bleeds gate .` (or `blood test`, `blood check` and `blood lint`)
   and quoting the output.

## Update or remove

- Blood: `blood update`; toolchains: `blood toolchain list`, `blood toolchain default <ver>`.
- The skill: pull this repository again and re-run the install route you used, or delete the
  `everything-bleeds` folder you (or the skills CLI) copied. For the plugin route, remove the
  plugin with your agent's own plugin command (`claude plugin --help`,
  `codex plugin --help`), not with a command copied from here.

## Building the tool

The repository's own tool is the root Blood package (`package.blood`, `src/main.blood`). Build it
with the Blood toolchain and Clang 16+ you already installed above, from the repository root:

```sh
blood build -o everything-bleeds .
./everything-bleeds sync     # copy skills/everything-bleeds into plugin/ and directory/
./everything-bleeds verify   # check the generated copies match skills/
```

`sync` and `verify` act on this repository's generated copies. `scripts/sync.sh` is a shim that
calls the Blood tool, so the old command keeps working. The original shell behavior is recorded in
`tools/sync/` (`original/` and `cases.jsonl`); the Blood port is tested against those cases.

The same binary carries the case checker. Build it once here and put it on `PATH`:

```sh
cd everything-bleeds
blood build -o everything-bleeds .
export PATH="$PWD:$PATH"       # or copy everything-bleeds into a directory already on PATH
```

Then, in any repository you are porting to Blood, run the checker against the unit directory
named in `TASK.md` (the conventions are in
[`skills/everything-bleeds/SKILL.md`](../skills/everything-bleeds/SKILL.md)):

```sh
everything-bleeds record  <unit-dir>   # run original/record.{mjs,py,go,sh} twice; recorded: N cases, stable: yes|no
everything-bleeds coverage <unit-dir>  # every cases.jsonl id has a case NN test; coverage: X/Y cases
everything-bleeds gate    <unit-dir>   # coverage + blood test + blood check + blood lint; gate: pass
everything-bleeds diff-cases <old> <new>  # added, removed, changed case ids between recordings
```

`everything-bleeds gate <unit-dir>` exits 1 on any failure; `record` and `coverage` too. `record`
only finds `original/record.mjs`, `record.py`, `record.go` and `record.sh`; Rust recorders use the
manual double run (`cargo run --example record` twice, see
[`languages/rust.md`](../skills/everything-bleeds/languages/rust.md)). Building the tool is not
required: without it, run the recorder with its own runtime and run the `blood` commands directly.
Only `sync`, `verify` and `scripts/sync.sh` need this repository's checkout.

## Working on this repository

After editing anything under `skills/`, run `scripts/sync.sh` (or `./everything-bleeds sync`) so
the plugin and directory copies match. Never edit `plugin/` or `directory/` by hand, and never
edit `cases.jsonl` (`examples/hello/cases.jsonl` or `tools/sync/cases.jsonl`) by hand.

Before finishing a change, run the root gate and the example's checks. With the checker built,
each gate is one command; the `blood` verbs remain the fallback:

```sh
blood build -o everything-bleeds .
./everything-bleeds gate --allow-no-cases .  # root package: coverage: skipped (no cases.jsonl) + test + check + lint
./everything-bleeds gate examples/hello      # worked example
# fallback, same checks:
blood test && blood check && blood lint
cd examples/hello
blood test && blood check && blood lint
```

The repository docs are plain Markdown: `README.md`, `docs/how-it-works.md`, this file,
`docs/upstream-sync.md` (the optional scheduled upstream-sync agent and its human setup
checklist) and `AGENTS.md`.
