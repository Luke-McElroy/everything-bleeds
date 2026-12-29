#!/usr/bin/env python3
"""Replay tools/sync/cases.jsonl against the built everything-bleeds CLI.

The recorded cases in tools/sync/cases.jsonl were written by
tools/sync/original/record.sh, which ran the original scripts/sync.sh inside a
fresh scratch root for each scenario (present / missing / stale canonical) and
recorded exit code, stdout, stderr, the plugin/ and directory/ trees, and
whether each copy matched the canonical skill byte for byte.

This script rebuilds the same fixture for each case and runs the Blood port
(`everything-bleeds sync <scratch-root>`) in that fixture instead of the shell
script, normalizes the scratch root to `<ROOT>` the way the recorder did, and
compares the observations to the case. Exit 0 only if every case matches.

Usage:
    python3 scripts/check_sync_cases.py [BINARY] [CASES]

Defaults: BINARY = <repo>/everything-bleeds, CASES = <repo>/tools/sync/cases.jsonl
"""

import difflib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def usage() -> str:
    return "usage: python3 scripts/check_sync_cases.py [BINARY] [CASES]"


def write_files(root: Path, files: dict) -> None:
    for rel, content in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)


def tree(root: Path, prefix: str) -> dict:
    """Map every file under root to its content, keyed by <prefix>/<rel>."""
    result = {}
    if root.is_dir():
        for p in sorted(root.rglob("*")):
            if p.is_file():
                result[f"{prefix}/{p.relative_to(root).as_posix()}"] = p.read_text()
    return result


def norm(text: str, tmp: Path) -> str:
    for cand in sorted({str(tmp), os.path.realpath(tmp)}, key=len, reverse=True):
        text = text.replace(cand, "<ROOT>")
    return text


def replay(binary: Path, case: dict) -> dict:
    """Rebuild one case's scratch root, run the Blood CLI sync there, observe."""
    args = case.get("args") or [{}]
    fixture = args[0] if isinstance(args, list) and args else {}
    canonical = fixture.get("canonical")
    pre = fixture.get("pre")

    tmp = Path(tempfile.mkdtemp(prefix="sync-replay-"))
    try:
        if canonical is not None:
            write_files(tmp / "skills" / "everything-bleeds", canonical)
        if pre:
            write_files(tmp, pre)
        proc = subprocess.run(
            [str(binary), "sync", str(tmp)],
            cwd=str(tmp),
            capture_output=True,
            text=True,
        )
        files = {}
        files.update(tree(tmp / "plugin", "plugin"))
        files.update(tree(tmp / "directory", "directory"))
        matches = {}
        src = tmp / "skills" / "everything-bleeds"
        for dest in ("plugin", "directory"):
            d = tmp / dest / "skills" / "everything-bleeds"
            same = src.is_dir() and d.is_dir() and tree(src, "src") == tree(d, "src")
            matches[dest] = bool(same)
        return {
            "exit": proc.returncode,
            "stdout": norm(proc.stdout, tmp).splitlines(),
            "stderr": norm(proc.stderr, tmp).splitlines(),
            "matches_canonical": matches,
            "files": files,
        }
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def expected_from_case(case: dict) -> dict:
    """The observation the recorder pinned: `ok`, or the failing-case fields."""
    if "ok" in case:
        return case["ok"]
    expected = {k: case[k] for k in ("exit", "stdout", "stderr", "files") if k in case}
    # The recorder defines a failing case's `error` as the first stderr line.
    if "error" in case:
        expected["error"] = case["error"]
    return expected


def show_diff(field: str, expected, actual) -> None:
    print(f"  mismatch in {field}:")
    if isinstance(expected, (dict, list)):
        exp_lines = json.dumps(expected, indent=2, sort_keys=True, ensure_ascii=False).splitlines()
        act_lines = json.dumps(actual, indent=2, sort_keys=True, ensure_ascii=False).splitlines()
        for line in difflib.unified_diff(exp_lines, act_lines, fromfile="expected", tofile="actual", lineterm=""):
            print(f"    {line}")
    else:
        print(f"    expected: {expected!r}")
        print(f"    actual:   {actual!r}")


def compare(case: dict, expected: dict, actual: dict) -> list:
    problems = []
    if "ok" in case:
        fields = ("exit", "stdout", "stderr", "matches_canonical", "files")
    else:
        fields = [f for f in ("exit", "stdout", "stderr", "files", "error") if f in expected]
    for field in fields:
        if field == "error":
            got = actual["stderr"][0] if actual["stderr"] else ""
        else:
            got = actual.get(field)
        if got != expected.get(field):
            problems.append(field)
    return problems


def main(argv: list) -> int:
    if len(argv) > 3 or (len(argv) >= 2 and argv[1] in ("-h", "--help")):
        print(usage(), file=sys.stderr if len(argv) > 3 else sys.stdout)
        return 0 if len(argv) >= 2 and argv[1] in ("-h", "--help") else 2

    binary = Path(argv[1]).resolve() if len(argv) >= 2 else REPO_ROOT / "everything-bleeds"
    cases_path = Path(argv[2]).resolve() if len(argv) >= 3 else REPO_ROOT / "tools" / "sync" / "cases.jsonl"

    if not binary.is_file() or not os.access(binary, os.X_OK):
        print(f"error: built CLI not found or not executable: {binary}", file=sys.stderr)
        print("build it first: blood build -o everything-bleeds .", file=sys.stderr)
        return 2
    if not cases_path.is_file():
        print(f"error: cases file not found: {cases_path}", file=sys.stderr)
        return 2

    cases = []
    for lineno, line in enumerate(cases_path.read_text().splitlines(), 1):
        if not line.strip():
            continue
        try:
            cases.append(json.loads(line))
        except json.JSONDecodeError as exc:
            print(f"error: {cases_path}:{lineno}: malformed JSON: {exc}", file=sys.stderr)
            return 2
    if not cases:
        print(f"error: {cases_path} has no cases", file=sys.stderr)
        return 2

    failed = 0
    for case in cases:
        case_id = case.get("id", "?")
        name = ""
        args = case.get("args") or [{}]
        if isinstance(args, list) and args and isinstance(args[0], dict):
            name = args[0].get("scenario", "")
        expected = expected_from_case(case)
        actual = replay(binary, case)
        problems = compare(case, expected, actual)
        if problems:
            failed += 1
            print(f"sync case {case_id}: FAIL ({name})")
            for field in problems:
                exp_value = expected.get(field)
                if field == "error":
                    got = actual["stderr"][0] if actual["stderr"] else ""
                else:
                    got = actual.get(field)
                show_diff(field, exp_value, got)
        else:
            print(f"sync case {case_id}: pass ({name})")

    total = len(cases)
    print(f"sync cases: {total - failed}/{total} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
