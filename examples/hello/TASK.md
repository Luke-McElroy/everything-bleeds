# TASK: `page_window` to Blood

- **Unit**: `pageWindow` in `original/paginate.mjs`
- **End state**: `cli` — the package ships as a Blood binary (`blood build --release`);
  the original stays in place until the user says cut over
- **Recorded behavior**: `cases.jsonl`, 12 cases, written by `original/record.mjs`
  (never edit it by hand; to add a case, add its input there and run it again)
- **Port**: `src/pages.blood` (`PageWindow`, `PageError`, `PageError.message`,
  `page_window`)
- **Tests**: `src/pages_tests.blood`, one test per recorded case, named `case NN`
- **Done when**: `blood check`, `blood lint` and `blood test` pass, and every line
  of `cases.jsonl` has a passing test named after its `id`

## Notes

- The original throws `RangeError: <message>`; the port fails with `PageError` and
  `PageError.message` returns the same words. Tests compare the message with the
  recorded `error` text.
- `perPage` is checked before `page` (case 11), and a page past the end clamps to
  `total` instead of failing (case 04). Both came from recorded answers.
- Open gap: none known for this unit. Inputs beyond `u64` are not representable and
  are not recorded; say so when reporting.
