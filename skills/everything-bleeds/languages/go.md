# Go ports

Go and Blood differ on almost every surface — errors as values, implicit interfaces, goroutines —
but the sequential core of a Go function maps cleanly: error returns become `fails`, slices become
`Vec`, maps become `Map`, and methods become functions with the receiver first. There is no bridge
or generated wrapper in this skill: the record program in `original/` writes `cases.jsonl`, and the
Blood tests named after each case id are the gate.

## Constructs

- **Errors**: `func f(x int) (int, error)` → `fn f(x: i64) -> i64 fails { ... }`; `if err != nil {
  return 0, err }` → `?` (or a `match` where the original branches on the error value). `errors.New("bad input")`
  → a `fails` enum variant whose message function returns `"bad input"` exactly; `fmt.Errorf("x: %w",
  err)` → a variant carrying the detail, its message text built to match; exported sentinels (`var
  ErrX = errors.New("...")`) → one variant per sentinel (`errors.Is` → equality on the variant,
  `errors.As` → `match`); a sentinel whose text is computed (`fmt.Errorf("%w: empty", ErrInvalid)`)
  → a variant that wraps it and prints the same text; `errors.Join` → a joined message in the
  recorded format. Tests compare the recorded `error` string: copy the original's words and build
  them the same way.
- **Panics**: Go panics on nil dereference, out-of-range index, divide by zero, a write to a nil
  map, and `panic("x")`. Record each (`defer recover()` in the recorder) and decide with the user
  per site: a `fails` variant carrying the recorded message (the Blood function declares it), or a
  Blood trap (`v[i]` traps). Do not silently turn a recorded panic into an ordinary return value.
- **nil**: a nil slice and an empty slice both have `len 0`, but `encoding/json` writes `null` for
  nil and `[]` for empty; a nil map reads like an empty one. If a recorded output is `null`, model
  the nil-ness (`Option<Vec<T>>`), because an empty `Vec` encodes as `[]`. A nil pointer receiver
  or nil interface parameter → `Option<...>` (or a separate function when only the non-nil path is
  recorded).
- **Numbers**: `int`/`int64` → `i64`, `uint`/`uint64` → `u64`, `byte`/`uint8` → `u8`, `int32`/`rune`
  → `i64`. `int16`/`uint16`/`uint32`/`float32` have no listed Blood type: pick `i64`/`u64`/`f64`
  and mask where the original's width shows in a case. Go integers wrap silently at their width
  (`int32` max + 1 is `-2147483648`): use `@overflow(wrap)` only for the arithmetic that wraps in
  recorded cases, and otherwise pick a width wide enough for every recorded input. `/` and `%`
  truncate as in Blood; integer division by zero panics in Go. `strconv.Itoa`/`FormatUint` →
  `std.text.push_i64`/`push_u64`; `strconv.ParseInt(s, 10, 64)` → `std.num.parse_i64(s)?`
  (`fails { Malformed, std.Overflow }`), `strconv.ParseFloat` → `std.num.parse_f64(s)?`;
  `strconv.FormatFloat` / `%g` shortest form → write it out if a case returns a float string.
- **Strings and bytes**: Go strings are bytes and Blood `str.len()` is bytes, so offsets and slices
  agree as long as the cut is on a boundary (Blood `s[a..b]` traps off-boundary; Go silently
  produces U+FFFD on output — a recordable difference). `for i, r := range s` → `for c in s.chars()`
  (code points as `u32`); invalid UTF-8 handling in `chars()` is not in the Blood card — check it
  against the case. `[]byte` → `std.bytes.Bytes` for building (`push_str`, `push_bytes`, `push_u64`,
  `.to_str()?` fails `Malformed`) or `Vec<u8>` for output. `strings.Split` → `.split(str)`,
  `strings.TrimSpace` → `.trim()`, `strings.HasPrefix`/`HasSuffix`/`Contains`/`ReplaceAll` →
  `.starts_with`/`.ends_with`/`.contains`/`.replace`, `strings.Join` → `std.text.join`;
  `fmt.Sprintf` → interpolation (`"$x"`, `"${e}"`) plus `std.text.push_u64`/`push_i64`.
  `strings.ToLower`/
  `ToUpper`/`EqualFold`: no case-mapping function is listed in the Blood card — implement the rule
  explicitly and pin it (Go lowercases rune by rune: `ΣΑΣ` → `σασ`, and `İ` → `i`).
- **Slices and maps**: `[]T` → `Vec<T>` — `append` → `.push(move x)`, `len` → `.len()`,
  `make([]T, n)` → `Vec.filled<T>(n, move v)` where one value fits, else a push loop; `s[i]` traps
  in both; `s[a:b]` → `.slice(a, b)` (a copy) or `.view_of()`/`.get_cloned(i)` for reads; `copy` →
  `.slice`/`push_bytes`. `map[K]V` → `std.Map<K, V>`: `v, ok := m[k]` → `.lookup(k)` (`Option<V>`),
  `m[k]` where a missing key is a failure → `.get(k)?` (fails `NotFound`), `delete(m, k)` → `.remove(k)`,
  `len(m)` → `.len()`. Go map iteration order is random: never let it reach output — sort the keys
  (`.keys_view()` then `.sort()`) or iterate in recorded order (`std.Map` keeps insertion order)
  and check the case. `map[T]struct{}` → `std.Set<T>` (`.insert(move x) -> bool`, `.contains(x)`,
  `.items_view()`); sort before output.
- **Structs with methods**: a pointer-receiver struct made by `New` or `New<Type>`
  (`NewStore(limit int) (*Store, error)` with `Put` and `Count`) is ported as a whole: one
  `pub struct Store` holding its state, the constructor as `pub fn Store.new(...)` returning it,
  and each method as a function taking the receiver first (mutation through a `mut` borrow at the
  call site; value receivers → plain parameters). No mutex is needed for a single-threaded port:
  calls on one value run one after another. A struct whose exported fields callers reach, an
  embedded type, or one shared between goroutines stays Go-side, or becomes functions that take
  its state as an explicit parameter (embedding → a field plus forwarding functions; no promoted
  methods). `String() string` → a `.message`/display function returning the recorded text — do
  not assume `@derive(Show)` matches Go's `fmt` output.
- **Interfaces**: Go interfaces are implicit and structurally satisfied; the Blood skill shows no
  implicit interface satisfaction and no dynamic dispatch. Port the shapes the recorded cases
  actually instantiate: an interface with a small fixed set of implementations → an enum with one
  variant per implementation plus `match`; an interface-typed parameter → accept the enum (or the
  concrete type when only one is ever passed); `any`/`interface{}` → an enum of the shapes the data
  takes, or `std.json.decode<T:std.Json>(s)?` into a `@derive(std.Json)` struct for JSON-like data.
  `io.Reader`/`io.Writer`-style streaming interfaces are a gap — take whole `Vec<u8>`/`Bytes` in the
  port or keep that layer in Go. Record which implementations reach the unit before choosing.
- **Goroutines, channels, locks**: `std.tasks.Tasks` covers most of it — `scope { fork { ... } }`
  (joins on exit), `all { a(), b() }` (waits for all; a failure cancels siblings and propagates),
  `race` (first result, cancels siblings), `race_ok` (first success, else first error),
  `with_timeout(d) { ... }`, `Task.join(move t) -> Result<T, E>` / `Task.join_ok(move t) -> T`, and
  `par_map(items, f)` / `par_for` for map-over-slice work (order preserved). Channels →
  `std.sync.Channel<T>`: `Channel.new(cap)` (0 = unbounded), `ch.send(move x)` (blocks),
  `ch.try_send(move x)` → `.Ok(())` / `.Err(.Full { item })` / `.Err(.Closed { item })`,
  `ch.recv() -> T fails { ChannelClosed }`, `ch.try_recv()` → `.Ok(item)` / `.Err(.Empty)` /
  `.Err(.Closed)`, `Channel.close(ch)`; close inputs before joining, close bounded outputs before
  joining blocked senders. `sync.Mutex` → `std.sync.Mutex<T>` (`Mutex.new(move v)`, `m.with { mut v
  => ... }`); `sync.WaitGroup` → `scope`; `sync/atomic` → `std.sync.Atomic<T>`. Functions using
  tasks `needs { std.tasks.Tasks }`; `main` omits `Tasks`. **Gaps**: `select` over several channels,
  `sync.Once`, `sync.RWMutex`, `sync.Cond`, `errgroup`, `context.Context` cancellation
  propagation and `go func()` fire-and-forget have no listed Blood equivalent — keep that
  concurrency in the Go caller and port the sequential core, or raise the gap with the user; do
  not fake `select` with polling.
- **Defer and filesystem**: `defer f.Close()` → `defer` / `errdefer`; `filepath.Join` →
  `std.path.join`; `os.ReadFile`/`WriteFile` → `std.sys.Fs.read_text` / `write` (or
  `std.sys.write_text`) inside `provide { std.sys.Host }` with `needs { std.sys.Fs }`.
- **`encoding/json`**: `json.Unmarshal` into a struct → `std.json.decode<T:std.Json>(s)?` with
  `@derive(std.Json)` (`@std.Json(omit_empty)` for `omitempty`); `json.Marshal` →
  `std.json.encode<T:std.Json>(v)`. For dynamic shapes `std.json.Cursor.new([u8])` (`.field(name)`,
  `.as_u64()`). Go writes struct fields in declaration order, HTML-escapes `<`, `>`, `&` by
  default, and writes nil slices as `null` — check the recorded bytes and write the text explicitly
  where it must match.

## Traps

- **Error text**: every `fmt.Errorf` verb (`%d` on an int64, `%v` on a struct, `%q`, `%x`) has
  Go-specific output. `%q` is `strconv.Quote`, not a generic debug format: Go keeps printable
  non-ASCII characters as they are and writes `\x00`, `\x7f`, `\ufeff`. Write the quoting rule
  explicitly and record control and non-ASCII characters. If only the presence of an error matters,
  ask the user before dropping the message — the tests here compare the recorded `error` string.
- **Map iteration order**: random per run in Go. Any recorded output that iterated a map was
  captured in one random order — never port that order as a rule; sort (or iterate a slice of
  keys) in the port and check the case still holds.
- **Integer width and overflow**: Go wraps at the declared width; pick a Blood width that matches
  the recorded case and use `@overflow(wrap)` only for the math that wraps.
- **Division and modulo**: both truncate toward zero; `x / 0` and `x % 0` panic in Go — record
  them as panics and decide the Blood mapping.
- **String case mapping**: `strings.ToLower` maps rune by rune (`ΣΑΣ` → `σασ`); `EqualFold` does
  simple folding; Unicode tables differ by Go version — write the rule for the recorded inputs
  rather than calling a generic helper.
- **Float text**: `%v` uses shortest representation (`1.5`, `1e+06`), `%g` switches form at large
  exponents — build float text explicitly when a case returns one.
- **`nil` vs empty**: JSON `null` vs `[]` (see Constructs); `append(nil, x)` works and matches an
  empty `Vec`, but a nil pointer must be `Option`.
- **`String()`/`fmt` of structs**: recorded text like `{1 2}` or `&{1 2}` has no std equivalent —
  write the function.
- **Concurrency in cases**: goroutine scheduling is nondeterministic — do not record timing-sensitive
  output; record results that are order-independent or after explicit joins/closes.
- **`cgo`, `unsafe`, `syscall`, `reflect`**: out of plain-port scope; keep in Go or ask the user.
- **`recover()`**: sweep panics into values at the call site; the port does not emulate it — model
  the panic sites as `fails` variants instead.
- **`init()` and package-level vars**: no init hook is listed in the Blood skill; pass state in by
  parameter or a `pub fn X.new(...)` constructor.
- **Multiple return values**: two non-error results become a struct or a tuple-like struct; do not
  flatten them into positional JSON without recording the shape.

## Recording

- The recorder is a small Go program that lives *in the original* (e.g. `original/record.go` in the
  original module, run from the unit root with `go run original/record.go`; it is never part of the
  Blood package). It calls the unit for each input, recovers panics, and writes one JSON line per
  case to `cases.jsonl`, same shape as `examples/hello/original/record.mjs`:

  ```json
  {"id":"05","fn":"page_window","args":[10,0,3],"error":"page must be >= 1","note":"..."}
  {"id":"01","fn":"page_window","args":[10,1,3],"ok":{"start":0,"end":3,"pages":4},"note":"..."}
  ```

  `encoding/json` writes the line, so escaping is Go's own. Run it with the Go toolchain (`go run
  original/record.go`) **before** writing the port. Never edit `cases.jsonl` by hand; to add a case,
  add its input and run the recorder again.
- Go's table-driven tests are a good source of inputs: copy their tables into the `inputs` list.
- What to record: every branch, each non-nil error with its exact text, each panic via `recover()`
  (`{"panic":"..."}`), nil slice vs empty slice results, map-iteration output (sorted before
  writing), `0`, width-boundary values that wrap, negative division/modulo, unicode (cut rune, `ΣΑΣ`,
  combining accents, invalid UTF-8 in a string), `%q`/`%v`/float-text outputs, both arguments
  invalid where check order decides the error. Pass the clock, seed and `rand` source in as inputs
  so cases are stable.
- Then port and write one test per line, named after the id
  (`test "case 05: page below one fails" { ... }`), as in `examples/hello/src/pages_tests.blood`.
  Done when `blood test`, `blood check` and `blood lint` pass (plus `blood build` for a binary) and
  every line of `cases.jsonl` has a passing test named after its id.
