#!/bin/sh
# Records what original/sync.sh does on the chosen fixtures and writes
# ../cases.jsonl. Run from anywhere: sh original/record.sh
#
# Every run builds fresh scratch roots with mktemp -d (the real plugin/ and
# directory/ trees are never touched): a scratch root gets scripts/sync.sh
# (a copy of original/sync.sh) plus the fixture files for one scenario. The
# script under test is run as `sh <scratch>/scripts/sync.sh` with cwd set to
# the scratch root, exactly like a caller running it from the repo root.
#
# Every line of cases.jsonl is one case: { id, fn, args, ok, note } or
# { id, fn, args, error, ... , note }. cases.jsonl is the ground truth for the
# port; do not edit it by hand. To add a case, add its fixture below and run
# this script again.
#
# The scratch root path is printed by the script in its "missing" message, so
# the recorder replaces it with the literal placeholder <ROOT> before
# recording stdout/stderr. Everything else is recorded byte for byte.
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

exec python3 - "$HERE" <<'PY'
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

here = Path(sys.argv[1]).resolve()
script = here / "sync.sh"
out_path = here.parent / "cases.jsonl"


def write_files(root, files):
    for rel, content in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)


def tree(root, prefix):
    """Map every file under root to its content, keyed by <prefix>/<rel>."""
    result = {}
    if root.is_dir():
        for p in sorted(root.rglob("*")):
            if p.is_file():
                result[f"{prefix}/{p.relative_to(root).as_posix()}"] = p.read_text()
    return result


def norm(text, tmp):
    for cand in sorted({str(tmp), os.path.realpath(tmp)}, key=len, reverse=True):
        text = text.replace(cand, "<ROOT>")
    return text


def run_fixture(canonical, pre=None):
    """Build a scratch root, run sync.sh there, return what a caller sees."""
    tmp = Path(tempfile.mkdtemp(prefix="sync-record-"))
    try:
        (tmp / "scripts").mkdir(parents=True)
        shutil.copyfile(script, tmp / "scripts" / "sync.sh")
        if canonical is not None:
            write_files(tmp / "skills" / "everything-bleeds", canonical)
        if pre:
            write_files(tmp, pre)
        proc = subprocess.run(
            ["sh", str(tmp / "scripts" / "sync.sh")],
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


# Every fixture is fixed text so repeated runs record identical bytes.
canonical_plain = {
    "SKILL.md": "# everything-bleeds\n",
    "languages/go.md": "// go notes\n",
    "languages/rust.md": "// rust notes\n",
}

canonical_v2 = {
    "SKILL.md": "# everything-bleeds v2\n",
    "languages/go.md": "// go notes v2\n",
}

stale_pre = {
    "plugin/keep.txt": "keep\n",
    "directory/keep.txt": "keep\n",
    "plugin/skills/everything-bleeds/SKILL.md": "# old copy\n",
    "plugin/skills/everything-bleeds/STALE.md": "remove me\n",
    "directory/skills/everything-bleeds/OLD.md": "stale\n",
}

scenarios = [
    (
        "01",
        "present-canonical",
        {"canonical": canonical_plain},
        canonical_plain,
        None,
        "canonical skill with nested file: both copies created byte-identical; stdout lines exact",
    ),
    (
        "02",
        "missing-canonical",
        {"canonical": None},
        None,
        None,
        "no skills/everything-bleeds: exit 1, stderr is 'sync.sh: missing <ROOT>/skills/everything-bleeds' (<ROOT> = repo root), nothing created",
    ),
    (
        "03",
        "stale-file-in-dest",
        {"canonical": canonical_v2, "pre": stale_pre},
        canonical_v2,
        stale_pre,
        "copies are replaced exactly: stale files removed, old SKILL.md overwritten, unrelated plugin/directory files kept",
    ),
]

lines = []
for case_id, name, inputs, canonical, pre, note in scenarios:
    obs = run_fixture(canonical, pre)
    args = {"scenario": name}
    args.update(inputs)
    if obs["exit"] == 0:
        case = {
            "id": case_id,
            "fn": "sync.sh",
            "args": [args],
            "ok": obs,
            "note": note,
        }
    else:
        # Failing original: exact text the script hands a caller is the first
        # stderr line; exit and the rest of stderr/files are pinned beside it.
        case = {
            "id": case_id,
            "fn": "sync.sh",
            "args": [args],
            "error": obs["stderr"][0] if obs["stderr"] else "",
            "exit": obs["exit"],
            "stdout": obs["stdout"],
            "stderr": obs["stderr"],
            "files": obs["files"],
            "note": note,
        }
    lines.append(json.dumps(case, ensure_ascii=False, separators=(",", ":")))

out_path.write_text("\n".join(lines) + "\n")
print(f"wrote {len(lines)} cases to {out_path}")
PY
