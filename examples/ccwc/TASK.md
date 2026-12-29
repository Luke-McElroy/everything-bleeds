# TASK: `ccwc` to Blood

- **Unit**: `ccwc` — `package main` in `original/goccwc/` (`main.go`, `stats.go`), vendored from
  `JohnCrickett/goccwc` @ `d75d0640841aa03f6e71578c6f1230b427500a2b` (MIT, kept at
  `original/goccwc/LICENSE`)
- **End state**: `cli` — the port ships as a Blood binary (`blood build -o ccwc .`,
  `blood build --release`); the original stays as reference until the user says cut over
- **Recorded behavior**: `cases.jsonl`, 22 cases, written by `original/record.go`
  (run from this directory: `go run original/record.go`; it builds `original/goccwc` from
  its own `go.mod` into a temp dir, runs the binary per case and writes `cases.jsonl` in the
  current directory — never edit it by hand; to add a case, add its input there and run it again)
- **Port**: `src/ccwc.blood`
- **Tests**: `src/ccwc_tests.blood`, one test per recorded case, named `case NN: <note>`
- **Done when**: `blood check`, `blood lint` and `blood test` pass in this directory (and
  `./everything-bleeds gate examples/ccwc` passes), `blood build` produces the `cli` binary, and
  every line of `cases.jsonl` has a passing test named after its `id`

## Notes

- Each case is a full CLI invocation, so `fn` is `"wc"` throughout:
  `args = { flags: [...], stdin: "...", files: { "a.txt": "..." } }`, `ok = { stdout: "...", exit: 0 }`.
  Stdin mode is `files == {}` (no filename arguments); file mode is `files` non-empty with the
  sorted file names passed as positional args after the flags.
- **Output format** (all cases): the width is the decimal digit count of the largest of the
  **four** counts (lines, words, bytes, chars) plus one, even when some flags are off; each selected
  count is right-aligned in a field of that width. Columns print in the fixed order
  lines, words, bytes, chars, joined by one space; then one space; then the filename. With no
  flags, the default is lines + words + bytes (chars is not printed, but its digit count still
  affects the width). `fmt.Println` adds the final newline.
- **Stdin mode** passes no filename, so the line ends with a trailing space before the newline
  (`" 0  0  0 \n"` for empty input, case 01).
- **File mode**: one row per file; when more than one filename is given, a final `total` row is
  printed after the per-file rows (cases 17, 18, 19).
- **Word algorithm quirk** (cases 01, 02, 08, 09): `prevChar` starts at `rune(0)`, which is not a
  space. A word is counted when `!unicode.IsSpace(prevChar) && unicode.IsSpace(charRead)`, and one
  more at EOF when `prevChar != 0 && !unicode.IsSpace(prevChar)`. Consequences: a leading space
  counts a phantom word (`" hello\n"` → 2 words, case 08); whitespace-only input counts 1 word
  (`"  \n"` → 1, case 09); empty input counts 0 (cases 01, 21); a trailing token without a newline
  is counted at EOF (`"hello"` → 1 word, `"a\nb"` → 2 lines, 1 word at EOF, cases 02, 11).
- **CRLF** (case 10): `\r` is whitespace, `\n` is a newline; a word ends at `\r`, so `a\r\nb\r\n`
  has 2 lines, 2 words, 6 bytes, 6 chars.
- **Chars** counts runes (`bufio.Reader.ReadRune`), not bytes: `café\n` is 6 bytes / 5 chars
  (case 06); `🙂🙂\n` is 9 bytes / 3 chars (case 13). `bytes` is the sum of UTF-8 byte lengths.
- **Multi-file total quirk** (case 18): `CalculateStatsWithTotals` accumulates lines, words and
  bytes into `totals` but never `chars`, so the `total` row prints `0` for chars: `-m` on
  `a.txt="café\n"`, `b.txt="🙂\n"` prints `" 5 a.txt\n 2 b.txt\n  0 total\n"`.
- Flags are Go `flag` package booleans (`-l`, `-w`, `-c`, `-m`); flags after the first filename
  are positional arguments in Go's parser — not recorded (all recorded flags precede filenames).

## Gaps (not recorded)

- **Unicode whitespace beyond ASCII**: Go's word rule uses `unicode.IsSpace` (NBSP U+00A0,
  U+2000..U+200A, U+2028, U+2029, U+3000, …). Only ASCII space, tab, CR and LF appear in the
  recorded cases; the port should still match Go's full `unicode.IsSpace` table, but those runes
  are not pinned by a case.
- **Missing/unreadable file**: `log.Fatal(err)` prints a timestamped log line (nondeterministic
  prefix) and exits 1 — excluded from recordings; all cases expect exit 0.
- **Unknown flag / `-h`**: Go `flag` package prints usage and exits 2 — usage text is Go-specific
  and excluded.
- **Invalid UTF-8 bytes** in stdin/files: `ReadRune` yields U+FFFD per bad byte while bytes still
  count the raw bytes — not recorded.
- **Flag spellings**: `-lw` combined single-dash, `-l=true`, `--`, `-l -l` — Go's `flag` parser
  accepts some of these; only individual flags are recorded.
- **Large/streaming inputs**: the algorithm is streaming; only small fixtures are recorded, and
  stdin is delivered as one complete string. Files with unusual names (spaces, Unicode, absolute
  paths) and the raw filename echo are not recorded.
