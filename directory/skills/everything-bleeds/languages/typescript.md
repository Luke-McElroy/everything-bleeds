# TypeScript and JavaScript ports

The unit is a function (or class) in the original `.ts` / `.js`; the port is a `.blood` file in the
same package. There is no bridge or generated wrapper in this skill: the record script in
`original/` writes `cases.jsonl`, and the Blood tests named after each case id are the gate. Read
the recorded cases before writing the port: they decide the types, the error text and the edge
behavior.

## Constructs

- **Errors**: `throw new RangeError("msg")` becomes a `fails { ...Error }` enum plus a `.message`
  function that returns the recorded text word for word (`"RangeError: msg"`); fail with
  `fail .Variant`, propagate with `?`, and catch with `try { ... } catch { e => ... }` where the
  original has a `try`/`catch`. A class of the original's own keeps its plain message text; a
  subclass of a built-in keeps the built-in prefix in the message. Tests compare the recorded
  `error` string, so copy class name and message exactly.
- **undefined and null**: `T | undefined`, `T | null`, optional parameters and parameters with
  defaults are `Option<T>`. Decide per parameter: a missing argument and an explicit `null` can
  mean different things in JS — record both (one case that omits the argument, one that passes
  `null`) and keep them apart in the port. `?.` becomes `if x is .Some(v)` (or
  `let .Some(v) = x else { ... }`); `x ?? fallback` is Blood's `x ?? fallback` or
  `x.unwrap_or(move fallback)`; `a?.b ?? c` is an `Option` chain (`if o is .Some(v)`).
- **Numbers**: JS has one `number` (f64); Blood needs a concrete type per value. Decide from the
  recorded inputs and the domain: counts, lengths and indices (non-negative integers) → `u64`;
  signed values or anything that goes through `|`, `&`, `^`, `<<`, `>>` → `i64`; fractional or
  JSON-style floats → `f64`. Parse text with `std.num.parse_u64(s)` / `std.num.parse_i64(s)`
  (`fails { Malformed, std.Overflow }`) or `std.num.parse_f64(s)` (`fails { Malformed }`), and
  convert with `.to_u64()` / `.to_i64()` / `.to_f64()` / `.to_u8()`. JS bitwise operators truncate
  to i32 (`>>>` to u32): mask explicitly before handing the value on. Pick the narrowest type the
  recorded cases allow; a `u64` chosen where the original returned `-1` fails a case, and that is
  the signal to use `i64`.
- **Strings**: JS counts UTF-16 code units; Blood `str` is UTF-8 bytes — `.len()` counts bytes,
  `.byte(i)` reads a byte, `.chars()` walks code points, and `s[a..b]` traps when the range is not
  on a UTF-8 boundary. A `.length`, `.indexOf`, `.slice` or `.substring` offset from a recorded
  case must be converted (count characters), never copied through. `split` / `lines` / `trim` /
  `starts_with` / `ends_with` / `contains` / `replace` / `find` map to the `str` methods;
  `join` → `std.text.join(xs, sep)`; number to text → `std.text.push_u64` / `std.text.push_i64`
  or interpolation (`"$n"`); `charCodeAt` → `.byte(i)` only for ASCII, `.chars()` otherwise.
- **Collections**: arrays → `Vec<T>`; `a[i]` is `undefined` out of range where Blood `v[i]`
  traps, so `arr[i] ?? fallback` becomes `v.get_cloned(i) ?? fallback` (or `.get_view(i)` for a
  read); `.push` → `.push(move x)`; `.length` → `.len()`; `.slice(a, b)` → `.slice(a, b)`;
  `.includes(x)` → `.contains(x)` (or `.get(u64)` → fails `NotFound`). `Map` keeps insertion
  order → `std.Map`: the order holds until `.remove`; use `mut .shift_remove(K)` when the order
  reaches output, `mut .remove(K)` when it does not. `Set` → `std.Set<T>`; do not assume
  `items_view()` iterates in insertion order — sort it before output and check the recorded case.
  `Object.keys` puts integer-like keys first in numeric order (`{b:1, 2:1, a:1, 1:1}` →
  `["1","2","b","a"]`): build that order explicitly if it reaches output. `sort` without a
  comparator is lexicographic, and a comparator goes through `.sort_by((T, T) -> Ordering fails E)`
  (`fails E`).
- **Classes**: a class becomes a struct plus functions (`pub fn Type.method(x: Type) -> ...`, the
  instance as first parameter); hierarchies and `instanceof` become an enum with a variant per
  class and `match`; method mutation is a `mut` borrow at the call site. Stored closures
  (`fn(..)`) cannot capture, so keep callbacks as function parameters or carry the captured
  values in a struct/enum.
- **RegExp**: the Blood std card lists no regex function; the Blood skill lists a `regex` package
  (`blood pkg add regex`) — add it or port the matching explicitly. Record the flags that change
  results: `i` without `u`, `g`, `m`, `s`, `y`, `d`, lookaround and backreferences. `test`/`exec`
  with `g`/`y` are stateful through `lastIndex`: port that state explicitly if it shows in cases.
- **Async**: `async`/`await` → `std.tasks.Tasks`. A function that awaits one thing at a time stays
  sequential. Parallel awaits become `scope { fork { ... } }` (joins on exit). `Promise.all` →
  `all { a(), b() }` (failure cancels and joins siblings, then propagates). `Promise.race`/`any` →
  `race` / `race_ok` (`race_ok` takes the first success and returns the first error only when all
  fail). `Promise.allSettled` → `fork` each and `Task.join(move t)` each result
  (`Result<T, E>`; `Task.join_ok(move t)` for infallible tasks). A timeout → `with_timeout(d) { ... }`
  (fails `std.tasks.Timeout`). Functions that use tasks `needs { std.tasks.Tasks }`; `main` omits
  `Tasks` from `needs`. `blood test --engine vm` runs the deterministic task engine on fibers.
  Port only the concurrency the cases show; a unit whose cases all settle in order is a plain
  synchronous function.
- **JSON**: `JSON.parse` / `JSON.stringify` → `std.json.decode<T:std.Json>(s)` (`fails { std.json.Bad }`)
  and `std.json.encode<T:std.Json>(T) -> str` with `@derive(std.Json)` structs; a field-level
  `@std.Json(omit_empty)` covers `undefined`/omitted fields. JS keeps string-key insertion order
  and emits no spaces: check the recorded string, and when it must match byte for byte write the
  text out. For dynamic shapes use `std.json.Cursor.new([u8])` (`.field(name)`, `.as_u64()`).

## Traps

- **Printing numbers**: JS gives `1e+21`, `1e-7` and `0` for `-0`; `std.text.show` / interpolation
  is not `Number.prototype.toString`. Build integer text with `std.text.push_u64` /
  `push_i64`; for `f64` check the recorded string and write the digits explicitly if it must
  match. `toString(16)`, `toFixed`, `toPrecision` and `toExponential` have no listed Blood helper.
- **Rounding**: `Math.round(-2.5)` is `-2` (halves toward +∞) and `Math.round(2.5)` is `3`;
  `(2.5).toFixed(0)` gives `"3"`. No rounding helper is listed in the Blood skill: write the rule
  in the port and pin it with cases.
- **Parsing**: `parseInt` / `parseFloat` read a prefix (`parseInt("12px")` is `12`), and
  `Number("")` is `0` while `Number("x")` is `NaN`; `std.num.parse_*` parse the whole string and
  fail. Reproduce the prefix rule only where a recorded case needs it.
- **NaN, Infinity, -0**: record them as inputs. `JSON.stringify` turns them into `null`;
  `NaN !== NaN`, `-0 === 0` and `Object.is` differ — port with `f64` and explicit checks. Use
  `f64` only where the value really can be one of these.
- **Sorting**: default `sort` compares as strings (`[10, 9, 1]` → `[1, 10, 9]`); a comparator
  returning `NaN` needs an explicit stable rule; modern JS sort is stable — check ties land in the
  same order after `.sort_by`.
- **Regex**: `/i` without `u` never matches a non-ASCII letter to an ASCII one (`ſ` and `s`, the
  Kelvin sign and `k`); lookaround, backreferences and the `y` flag need engine support the Blood
  `regex` package may not have; the `d` flag and `lastIndex` are UTF-16 offsets.
- **Lone surrogates**: a JS string can hold one; Blood `str` is UTF-8 and cannot —
  `std.text.from_utf8` fails `{ Malformed }`. Record such input and report it as a difference
  rather than altering the string.
- **Intl, localeCompare, normalize, toLocale\***: ICU data; V8 splits katakana compounds that
  other ICU builds keep whole. Record CJK, Thai and accented inputs; write the rule explicitly if
  cases depend on it, or declare it out of scope.
- **Dates**: `Date.parse` and `new Date(string)` accept formats no fixed parser agrees on and read
  zoneless date-times in local time. Port only the formats the recorded data holds, and pass dates
  in as inputs (or fix the clock in the record script) so cases are stable.
- **URL, URLSearchParams, atob, btoa, TextDecoder**: WHATWG behaviour (`atob` validates, `btoa`
  takes Latin-1, `TextDecoder` replaces bad UTF-8 and drops a BOM). Write it explicitly where
  cases cover it.
- **Clock and random** (`Date.now()`, `new Date()`, `Math.random`, `crypto.randomUUID`): fix them
  in the record script — pass time and seed as inputs or substitute a fixed clock — before
  recording, or the cases will not reproduce.
- **`arguments`, dynamic `this`, getters with side effects**: keep to declared parameters; these
  are not portable — record only what the data uses.

## Recording

- Write `original/record.mjs` next to the original (see `examples/hello/original/record.mjs`):
  import the unit, list `inputs` (`id`, `args`, `note`), call each inside `try`/`catch`, and write
  one JSON line per case to `cases.jsonl`:

  ```json
  {"id":"05","fn":"page_window","args":[10,0,3],"error":"RangeError: page must be >= 1","note":"..."}
  {"id":"01","fn":"page_window","args":[10,1,3],"ok":{"start":0,"end":3,"pages":4},"note":"..."}
  ```

  Run it with the original's runtime (`node original/record.mjs`; a `.ts` original needs a Node
  that strips types or `tsx`) **before** writing the port. Never edit `cases.jsonl` by hand; to
  add a case, add its input and run the script again.
- `await` the call in the record script (an unawaited promise serialises as `{}`), and record a
  rejection as `error` with `` `${e.name}: ${e.message}` ``.
- What to record: every branch, each `throw` with its exact class and message, empty
  string/array/object, `0`, `-0`, `NaN`, `Infinity`, `Number.MAX_SAFE_INTEGER` and
  `-Number.MAX_SAFE_INTEGER`, `undefined` omitted vs passed, `null` vs `undefined`, emoji and
  surrogate pairs (and a lone surrogate if strings are accepted), unicode case edges, map/object
  key ordering, and both arguments invalid where check order decides the error.
- Then port and write one test per line, named after the id
  (`test "case 05: page below one throws" { ... }`), as in `examples/hello/src/pages_tests.blood`.
  Done when `blood test`, `blood check` and `blood lint` pass and every line of `cases.jsonl` has
  a passing test named after its id.
