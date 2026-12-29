# Python ports

The unit is a function (or class) in the original `.py`; the port is a `.blood` file in the same
package. There is no bridge or generated wrapper in this skill: the record script in `original/`
writes `cases.jsonl`, and the Blood tests named after each case id are the gate. Python is
dynamic and Blood is explicit, so the recorded cases — not the hints — decide every type the port
declares.

## Constructs

- **Types**: every parameter and return gets an explicit Blood type. Start from the hints when
  they exist and from what `cases.jsonl` actually passes when they do not; where a value is a
  dict/JSON-like blob, `std.json.decode<T:std.Json>(s)` into an `@derive(std.Json)` struct, or an
  enum of the shapes the recorded data takes. A branch the cases never exercise is not ported;
  say so. `Optional[T]` and `T | None` are `Option<T>`.
- **Errors**: `raise X("msg")` → a `fails { ... }` enum plus a `.message` function returning the
  recorded words; built-ins keep their class name in the message (`"ValueError: msg"`), the
  original's own classes keep their message (or dotted path) — the tests compare the recorded
  `error` string, so copy it exactly. `fail .Variant` raises, `?` propagates, `try { ... } catch
  { e => ... }` is `except`, and `raise ... from e` keeps the cause in a variant field if a case
  prints it.
- **None and defaults**: a parameter whose default is `None` takes `Option<T>`; a parameter whose
  default is a literal (`per_page=10`) is a real value unless callers pass `None` — record a case
  that passes `None` to decide. `x is None` → `.is_none()`, `d.get(k, default)` →
  `m.lookup(k) ?? default`, `x or fallback` on `None` values → `??`, `if x is not None:` →
  `if x is .Some(v)` or `let .Some(v) = x else { ... }`.
- **Numbers**: Python `int` never overflows. Pick `u64` / `i64` from the recorded value range;
  `std.num.parse_u64(s)` / `parse_i64(s)` fail `std.Overflow` where the original just grew — record
  huge integers (beyond 2**53 and `i64` max) so that decision is visible rather than assumed. `/`
  always yields a float → `f64` (`.to_f64()`), while `//` and `%` are floor-based (see Traps).
  `bool` is an `int` in Python: `True`/`False` flowing into arithmetic are `1`/`0`; record it
  before deciding. `round(x, n)` and `divmod` results: check the recorded case.
- **Strings**: `len`, indexing and slicing count code points in Python — use `.chars()` (code
  points as `u32`), never byte offsets; Blood `.len()` is bytes and `s[a..b]` traps off a UTF-8
  boundary. `str.join` → `std.text.join(xs, sep)`; `f"hi {name} ({n + 1})"` → `"hi $name (${n + 1})"`;
  `str(int)` → `std.text.push_u64` / `push_i64`; `repr()` and `str(dict)` / `str(list)` text must
  be written out if a case returns it.
- **Collections**: `list` → `Vec<T>` (index traps on both sides; `.get_cloned(i)` → `Option<T>`
  where the original checks bounds or `in`; `.append` → `.push(move x)`); `dict` keeps insertion
  order → `std.Map<K, V>` (same order until `.remove`; use `mut .shift_remove(K)` when order
  reaches output; `d[k]` raising `KeyError` → `.get(k)?` which fails `NotFound`, `d.get(k)` →
  `.lookup(k)`); `set` → `std.Set<T>` (no iteration order: sort `items_view()` before output);
  `tuple` of fixed shape → a struct, homogeneous pair/list → `Vec<T>`; `bytes`/`bytearray` →
  `std.bytes.Bytes` (`push_str`, `push_bytes`, `.to_str()?` fails `Malformed`) or `Vec<u8>`.
  Iterating `sorted(d)` / `sorted(keys)` → `.keys_view()` then `.sort()`.
- **Classes**: classes → structs plus `pub fn Type.method(x: Type) -> ...` (`self` is the first
  parameter; `@dataclass` → struct); inheritance and `isinstance` chains → an enum with the
  variants the cases instantiate and `match`; properties → functions. `__repr__` / `__str__` /
  `__eq__` output that reaches cases is a function returning the same text, pinned by a case.
- **Generators and iterators**: a `yield` over finite data, or lazy `map`/`filter` consumed once,
  → `Vec<T>` or a `for` loop; an infinite or streaming generator is a gap — port the consumer's
  sequential core and record only finite cases.
- **Exceptions as control flow**: `StopIteration`, `KeyError` on `next`/`d[k]`, `ValueError` from
  `int(s)`, `IndexError` → `Option<T>` / `?` / a `fails` variant the port matches on. A bare
  `except:` that swallows everything has no Blood equivalent — record the cases that actually hit
  it and port the specific handling.
- **JSON**: `json.loads` into a struct → `std.json.decode<T:std.Json>(s)` (`fails { std.json.Bad }`)
  with `@derive(std.Json)`; `json.dumps(obj)` by default puts `", "` and `": "` separators and
  ASCII-escapes non-ASCII, which `std.json.encode` will not reproduce byte for byte — check the
  recorded string and write the text explicitly (or normalise) when it must match. For dynamic
  shapes use `std.json.Cursor.new([u8])` (`.field(name)`, `.as_u64()`).

## Traps

- **Floor division and modulo**: `//` floors and `%` takes the divisor's sign (`-7 // 2` is `-4`,
  `-7 % -2` is `-1`, `-7 % 2` is `1`); integer `/` in Blood truncates. Write the floor rule
  explicitly and pin it with negative cases.
- **Rounding**: `round(2.5)` is `2` and `round(0.5)` is `0` (halves to even). No rounding helper
  is listed in the Blood skill: write the rule in the port.
- **NaN in comparisons**: `max(nan, 1, 2)` is `nan` (the first value wins unless a later one
  compares greater); `min`/`max` over lists and `sorted` of floats containing NaN need that order
  written out.
- **Chained comparisons and bools**: `0 < x < 10` → `x > 0 && x < 10`; `isinstance(True, int)` is
  true — a bool stored in an int field needs a decision.
- **Lone surrogates**: a `str` can hold one (from `errors="surrogateescape"`); Blood `str` is
  UTF-8 and `std.text.from_utf8` fails `{ Malformed }`. Record such input and report it as a
  difference, or carry the code points (`.chars()` yields `u32` values).
- **Letters and case**: `str.isalpha` takes letters only; `str.isalnum` / `isspace` / `strip()`
  use different rules than any single Blood call; `lower()` / `upper()` / `casefold()` apply
  Unicode mappings code point by code point. Write the rule explicitly for the recorded inputs.
- **Float text**: `str(0.1 + 0.2)`, `str(1e16)`, `f"{x:.2f}"` and `repr(float)` (shortest
  round-trip) differ from general-purpose float printing — build the text explicitly where a case
  returns a float.
- **Ordering**: `sorted` is stable and takes a key; equal keys must stay in input order. A dict
  keeps insertion order, but a key removed and re-inserted moves to the end.
- **Hashing order**: `set` iteration order comes from Python's hash seed — never let it reach
  output; sort first. `hash()` of `str` is salted per process: a recorded hash is not behaviour to
  match — record with a fixed `PYTHONHASHSEED` and port the computation only if the algorithm is
  part of the contract.
- **Clock and random** (`time.time`, `datetime.now`, `random`, `uuid.uuid4`): pin them in the
  record script (fixed time, seeded generator, or values passed in as inputs) before recording;
  cases recorded without that are not reproducible.
- **numpy / pandas / numba / Cython / JIT**: array and dataframe shapes do not come from plain
  Blood std; port the function with a caller that takes plain lists, or keep it out of scope.
  Code already compiled by numba/Cython/JIT gives little back from a port. Record the app instead
  of the library.
- **`*args`, `**kwargs`, decorators with hidden behaviour**: replace with explicit parameters or a
  struct; a truly open-ended kwargs map → decode from JSON into a `@derive(std.Json)` struct, or
  declare it out of scope. A decorator that changes the signature is part of the unit's behaviour —
  record through it, port what it does.
- **Mutation during iteration**: `for k in d: del d[k]` raises in Python and has no direct Blood
  form — record what the original does on those inputs and write an explicit loop over
  `keys_view()`.

## Recording

- Write `original/record.py` next to the original (same shape as
  `examples/hello/original/record.mjs`): import the unit, list `inputs` (`id`, `args`, `note`),
  call each in `try`/`except`, and write one JSON line per case to `cases.jsonl`:

  ```json
  {"id":"05","fn":"page_window","args":[10,0,3],"error":"ValueError: page must be >= 1","note":"..."}
  {"id":"01","fn":"page_window","args":[10,1,3],"ok":{"start":0,"end":3,"pages":4},"note":"..."}
  ```

  Record errors as `` f"{type(e).__name__}: {e}" ``. Run it with the original's interpreter
  (`python3 original/record.py`) **before** writing the port. Never edit `cases.jsonl` by hand; to
  add a case, add its input and run the script again.
- Pin nondeterminism in the script: fixed time, a seeded `random.Random(seed)`, `PYTHONHASHSEED=0`
  (or sort any set/dict-key output before writing it).
- What to record: every branch, each `raise` with its exact type name and message, `None` passed
  vs the argument omitted (when there is a default), empty list/dict/str, `0`, `-0.0`, `nan`,
  `inf`, ints beyond 2**53 and `i64` max, negative floor-div/mod values, float-to-text outputs
  (`str`, `repr`, `f"{x:.2f}"`), emoji / combining accents / CJK / a lone surrogate, set iteration
  sorted, and both arguments invalid where check order decides the error.
- Then port and write one test per line, named after the id
  (`test "case 05: page below one raises" { ... }`), as in `examples/hello/src/pages_tests.blood`.
  Done when `blood test`, `blood check` and `blood lint` pass and every line of `cases.jsonl` has
  a passing test named after its id.
