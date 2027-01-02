# Rust ports

Rust and Blood are close enough that the port is mostly a syntax translation: record the
original's behavior, then translate each construct the unit uses into the Blood forms the Blood
skill and `blood guide language` list — and stop where Blood has no equivalent. There is no bridge
or generated wrapper in this skill: the record program in `original/` writes `cases.jsonl`, and
the Blood tests named after each case id are the gate.

## Constructs

- **Paths and calls**: `::` becomes `.` everywhere — `u64::MAX` → `std.u64.MAX`,
  `str::parse::<u64>()` → `std.num.parse_u64(s)?`, `MyError::BadInput` → `MyError.BadInput`, and
  `Vec::new()` → `[]` or `Vec.new<T>()`; `Map::new()` → `Map.new<K, V>()`. `String::from("x")` is
  just `"x"` (a `str` literal). Field access and method calls keep `.`.
- **Bindings and mutation**: no `let mut`: `let mut i = 0` → `let i: u64 = 0` (`i += 1` still
  works). `&mut x` at a call becomes `f(mut x)`; passing ownership is `f(move x)`; dot `mut` is
  automatic. `for i in 0..n` and `1..=n` work; a mutating `while` counter → `loop (i: u64 = 0) { ...
  continue(i + 1) }`. No trailing `;`, one statement per line, `//` comments only (no `/* */`).
- **Borrows and ownership**: no `&`/`&mut` in signatures — parameters borrow unless the call says
  `mut`/`move`. `&str`/`String` → `str`, `&[T]` → `[T]`, `&mut Vec<T>` → `mut Vec<T>` (a `Vec`
  auto-borrows as `[T]`); `v.len()` stays `.len()`; `v.get(i)` → `v.get(i)?` or `.get_cloned(i)`
  → `Option<T>`; `v[i]` traps. Returning a reference into a buffer → `get_view` / `view_of()`
  (a view does not keep the buffer alive). Overlapping mutable borrows (`split_at_mut`,
  `chunks_mut`) → `v.items.slice_mut(a, b)`. `Rc`/`Arc` →
  `Shared<T>` (linear: `share()` inside `fork`, `Shared.release`). `RefCell`/`Cell`/`Mutex` →
  `std.sync.Mutex<T>` (`Mutex.new(move v)`, `m.with { mut v => ... }`) when the cases show interior
  mutation. Stored closures `fn(..)` cannot capture — carry captured state in a struct or enum.
- **Types and derives**: only the derives the Blood skill lists: `@derive(Copy)`,
  `@derive(Copy, Eq, Show)`, `@derive(std.Json)` for JSON. `Debug`/`Display` text → `Show` via
  `std.text.show<T:Show>(T)` or an explicit `.message`/display function. `Clone` on a non-`Copy`
  struct → write a clone function (only `str`'s `.clone()` is listed). `enum` → `@derive(...) pub
  enum E { A, B }` (construction `E.A`, failure `fail .A`); struct fields are `pub` or `priv`, one
  per line, no commas. `impl Type { fn m(self) }` → `pub fn Type.m(x: Type) -> ...` with the
  receiver first; `&mut self` → first parameter taken by `mut` at the call site.
- **Option and Result**: same names — `Some(x)` → `.Some(x)`, `None` → `.None`, `Ok(x)` → `.Ok(x)`,
  `Err(e)` → `.Err(e)`; `if let Some(v) = x` → `if x is .Some(v)` or `let .Some(v) = x else { ... }`;
  `match` keeps guards (`x if ...`). `?` propagates through a `fails` function; `unwrap()` → `?`
  (or `?? fallback`), `ok_or`/`map_err` → `match`/`if x is .Some(v)` (those methods are not in the
  Blood card; `Option.map` is, taking `move` and allowed to fail); `Entry` API → `.lookup` /
  `.insert` / `.contains`.
- **Errors**: `fn f() -> Result<T, E>` → `fn f(...) -> T fails { E }`; `Err(MyError::BadInput)` →
  `fail .BadInput`. `needs { S }` and `fails { E }` go after the return
  type: `fn f(x: T) -> U needs { S } fails { E }`. File I/O is `std.sys.Fs` (in `Host`,
  `needs { std.sys.Fs }`); `impl Display`/`impl Error` → a `.message` function returning the text
  the recorded `Err` prints, word for word. `blood test` prints failures with that text; tests
  compare the recorded `error` string.
- **Traits and generics**: only the traits the Blood skill names carry a bound — `Show`, `Eq`,
  `Hash` (Map/Set keys), `Copy` (`@derive(Copy)`), `std.Json` (`@derive(std.Json)`). `T: MyTrait`
  with several impls → an enum plus `match`, or the concrete types the cases use; `Box<dyn Trait>`
  → enum; a generic function → concrete types, or `T: Copy`/`Show` where listed. Run `blood guide
  language` before assuming any trait syntax beyond these.
- **Iterators and closures**: `.iter().map(..).filter(..).collect()` → `for x in xs` loops with
  `.push(move x)`, or `xs.filter { x => x.ok }`; closures `|x| x + 1` → `{ x => x + 1 }`.
  `.enumerate()` → a counter; `zip` → index with `.get_cloned(i)`.
- **Numbers**: `u64::MAX` → `std.u64.MAX`; `as` casts → `.to_u64()` / `.to_i64()` / `.to_f64()` /
  `.to_u8()`; `wrapping_*` → `@overflow(wrap)` on the function/block that must wrap (wrapping math
  only); `checked_*` → a `fails` variant or `Option`; `parse::<u64>()` → `std.num.parse_u64(s)?`
  (`fails { Malformed, std.Overflow }`), `parse::<f64>()` → `std.num.parse_f64(s)?`; `a.max(b)` /
  `min` / `clamp` → `std.num.max` / `min` / `clamp`; integer text → `std.text.push_u64(mut s, n)` /
  `push_i64`.
- **Printing and macros**: `println!`/`print!` → `std.sys.Stdio.write_out(s)?` inside
  `provide { std.sys.Host }` (or return the string from the unit and print in `main`);
  `eprintln!` → `std.sys.Stdio.eprintln(s)` on a function with `needs { std.sys.Stdio } fails {
  std.sys.IoError }` (inside `provide { std.sys.Host }`); `dbg!` (debug-only) → a temporary
  `dbg(expr)` removed before the gate; `format!` → `"hi $name (${u.age + 1})"`; `vec![]` → `[]`;
  `panic!`/`unreachable!` → `fail .Variant` whose message is the recorded text (or let it trap —
  decide from the recorded case); `assert!`/`assert_eq!` → `assert`. Building text in a `String` →
  `std.bytes.Bytes` (`push_str`, `push_u64`, `.to_str()?`).
- **Collections**: `Vec<T>` is `Vec<T>` — `.push(move x)`, `.pop()?` (fails `NotFound`), `.sort()`,
  `.sort_by((T, T) -> Ordering fails E) fails E`, `.slice`, `.view_of()`, `.clear()`, `.get_cloned`,
  `.len()`. `HashMap` → `std.Map` (insertion order kept; `std.OrderedMap` keeps order after
  `.remove`; `std.SecureMap` for untrusted keys); `HashSet` → `std.Set`; `BTreeMap`/`BTreeSet` →
  `std.OrderedMap`/`std.Set` only if sorted iteration is what the cases show — otherwise sort
  `keys_view()`/`items_view()` before output.
- **Modules**: `std::...` → `std....`; `mod`/`use` → a `namespace a.b` line at the top of the
  `.blood` file. Confirm any std name with `blood show --docs <sym>` / `blood map --sig 'std.*'`
  before using it; do not invent one.
- **Toolchain**: no `cargo`, no `clippy`, no `rustfmt`. Inner loop is `blood test` (it syncs disk
  edits; checks the selected tests and what they reach); the finish gate is `blood check` +
  `blood lint` (and `blood build` for a binary). Dependencies: `blood pkg add <name>` where the
  Blood skill lists a package; `Cargo.toml` deps are not ported.
- **Tests**: `#[test] fn` → `test "case NN: note" { assert ... }`; `assert_eq!(a, b)` → `assert a == b`;
  `?` works inside a test (`page_window(10, 1, 3)?`). `blood test` exits `2` on zero matches.

## Traps

- **Overflow**: Rust debug panics on integer overflow and release wraps; Blood arithmetic runs at
  the width you declare. Pick a width for the recorded inputs, and use `@overflow(wrap)` only where
  the recorded cases show wrapping (record `u64::MAX + 1` when the original's shipped profile
  wraps).
- **Borrows at the call site**: `f(&mut v)` becomes `f(mut v)` and `f(v)` (owned) becomes
  `f(move v)`; a missing `mut`/`move` is a compile error, and `for x in mut xs` forbids aliasing
  `xs`. A method returning `&T` into a buffer → `get_view` / `get_cloned`.
- **`?` error conversion**: Rust `?` converts via `From`; Blood's `?` propagates the declared
  `fails` set, so map errors explicitly (`match`/`if` + `fail`) where Rust relied on `From`.
- **`match` and Copy**: `match` copies enum payloads; `Copy` comes only from `@derive(Copy)`. Large
  payloads that must not copy → a flat non-`Copy` struct or `move`.
- **Float text**: `{}`, `{:?}` and `format!("{:.2}")` on `f64` — no guarantee Blood's float
  printing/`to_str()` matches Rust's shortest round-trip; check the recorded string and write the
  digits explicitly if it must match.
- **Sorting**: `.sort_by` can fail in Blood (`fails E`) where Rust's is infallible; an inconsistent
  comparator behaves differently. Check equal-key order against the case (Rust `sort_by` is stable,
  `sort_unstable_by` is not).
- **No dynamic dispatch**: the Blood skill shows no trait-object syntax; `dyn Trait` in the cases
  → enum dispatch. Don't assume a trait bound compiles until `blood check` agrees.
- **`std` differences**: no `std::io::Read`/`Write` traits in the card — file I/O is `std.sys.Fs`
  (`needs { std.sys.Fs }`, in `Host`), stdio is `std.sys.Stdio.write_out(s)?` / `read_in`.
  `std::env::args()[0]` is the program name in Rust; Blood `std.os.args()[0]` is the first
  argument. `std.os.print` needs `std.os.Libc` (FFI), so prefer `Stdio`.
- **Lifetimes**: no lifetime annotations; data that outlives a borrow is owned (`move`d in, or
  `.clone()`d where the type has it) or a view whose owner is still in scope.
- **`blood test` scope**: it runs the tests you select and what they reach; a bare name selecting
  more than 500 tests, or widening beyond 500, needs `--all-reaching`. `blood test` exits `2` when
  zero tests match — a typo in the test name reads as a failure.
- **`#[cfg(test)]` helpers, macros, `include!`, build scripts**: not portable — the unit's public
  behaviour is what the recorded cases call; move any macro expansion into the recorded inputs.

## Recording

- The original is Rust, so the recorder is a small Rust program that lives *in the original* (e.g.
  `original/record.rs` declared as a `[[example]]` named `record` with an explicit `path`, or
  `examples/record.rs` in the original crate; it is never part of the Blood package). It calls the
  unit for each input and prints one JSON line per case to `cases.jsonl`, same shape as
  `examples/hello/original/record.mjs`:

  ```json
  {"id":"05","fn":"page_window","args":[10,0,3],"error":"RangeError: page must be >= 1","note":"..."}
  {"id":"01","fn":"page_window","args":[10,1,3],"ok":{"start":0,"end":3,"pages":4},"note":"..."}
  ```

  Write the JSON yourself (`format!`, escaping strings) or with a serializer the original already
  depends on. **Recorder support (manual fallback):** the `everything-bleeds record` checker only
  finds `original/record.mjs`, `record.py`, `record.go` and `record.sh`; it does not support Rust
  recorders, so a Rust unit uses the documented manual double run. Run the recorder **twice** with
  the original's toolchain (`cargo run --example record` inside the original crate, standardizing
  on `--example record`, not a `--bin`), saving each run's `cases.jsonl`, and compare the two files
  byte for byte. A difference means the recording is unstable (clock, randomness, hash order):
  pin it or drop the input before porting. Then restore the stable `cases.jsonl` and run
  `everything-bleeds diff-cases <old> <new>` yourself if you kept the previous copy. Run it
  **before** writing the port. Never edit `cases.jsonl` by hand; to add a case, add its input and
  run the recorder again.
- `Err` paths record `"error": "<the Display text>"`; panics are wrapped in `std::panic::catch_unwind`
  and recorded as `{"id":...,"fn":...,"args":...,"panic":"<message>","note":...}` so the port has a
  defined target. Record the profile the user ships: debug and release differ on overflow.
- What to record: every branch, each `Err` with its exact `Display` text, panics, empty
  slice/string/map, `0`, `u64::MAX`, `i64::MIN`, `i64::MIN + 1` and one wrapping addition, NaN and
  infinity, unicode (combining marks, CJK, emoji), stable-sort ties, and both arguments invalid
  where check order decides the error. Pass time, seeds and thread counts in as inputs so cases
  reproduce.
- Then port and write one test per line, named after the id
  (`test "case 05: page below one fails" { ... }`), as in `examples/hello/src/pages_tests.blood`.
  Inner loop `blood test`; once at the end `blood check` and `blood lint` (plus `blood build` for a
  binary). Done when all pass and every line of `cases.jsonl` has a passing test named after its id.
