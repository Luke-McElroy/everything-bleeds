# Everything Bleeds

Move an app to Blood one piece at a time, and check every piece against the original.

The plugin teaches your coding agent the Everything Bleeds workflow. The agent picks one unit, records what the original returns on real inputs, writes the Blood version and tests it against every recorded case. A piece counts as done only when its port passes every recorded case.

It comes with references for a whole-app port, a new app written in Blood from the start, and per-language notes for the original you are porting from.

## What you need

- The Blood toolchain (`blood` on PATH), which you install yourself from [github.com/anomalyco/blood](https://github.com/anomalyco/blood). The plugin never installs it for you.
- A C compiler: Blood needs Clang 16+ to build and test ports (macOS 15+ arm64, Linux x86-64-v3, or Linux arm64)
- Whatever your app already needs to run, for example Node or Python

## Try it

Ask your agent one of these:

- "Move this function to Blood and check it against what the original returns."
- "Rewrite this app in Blood one piece at a time, starting with the unit that matters most."
- "Start a new Blood app from this idea spec-first: record the user-facing cases and get my approval before writing the app."

If a piece would not be better in Blood, the answer is to keep the original.

## Your code and data

The plugin contains instructions only: no server, no hooks, no scripts. It ships no binary and opens no network connection of its own. The `blood` tool runs on your computer and needs no account from this plugin. Recorded cases are saved in your repository, so read them before you commit.

## Help

[Source code](https://github.com/Luke-McElroy/everything-bleeds) · [Report a problem](https://github.com/Luke-McElroy/everything-bleeds/issues) · [Blood](https://github.com/anomalyco/blood)

MIT license.
