# Auxlib

From a Teal checkout, run the examples with `./tl run example.tl` or check
them with `./tl check example.tl`.

When you run generated Lua directly, put the compiled auxlib modules on
`package.path`. Install the runtime packages listed in the
[`luv`](async/luv.md) and [SQLite](database/sqlite.md) guides if you use
those adapters.

## Use Auxlib with Xmake

Add `add_deps("tl.auxlib")` to the target that uses Auxlib. The target must
use the `tl` rule. Use `xmake run` to run the target with its compiled
dependencies. To build the Auxlib modules separately, run:

````sh
xmake build tl.auxlib
````

## Modules

| Module | Use |
| --- | --- |
| [`auxlib.argparse`](argparse.md) | Parse command-line arguments and generate help. |
| [`auxlib.async`](async/index.md) | Schedule coroutine tasks and wait for their results. |
| [`auxlib.async.frame`](async/frame.md) | Advance a scheduler with frame deltas. |
| [`auxlib.async.luv`](async/luv.md) | Run a scheduler on the `luv` event loop. |
| [`auxlib.database`](database/index.md) | Query a database through a provider. |
| [`auxlib.database.sqlite`](database/sqlite.md) | Open a SQLite connection with `lsqlite3`. |
| [`auxlib.ffi`](ffi.md) | Declare typed bindings for LuaJIT FFI. |
| [`auxlib.format`](format.md) | Interpolate Teal expressions in strings. |
| [`auxlib.iterator`](iterator.md) | Transform and consume Lua iterators and wrapped generators. |
| [`auxlib.math`](math.md) | Clamp, interpolate, and ease numeric values. |
| [`auxlib.Object`](object.md) | Add a type tag and method lookup to a record. |
| [`auxlib.operators`](operators.md) | Pipe values and bind fields to locals. |
| [`auxlib.struct`](struct.md) | Build records with constructors and property validation. |
| [`auxlib.testing`](testing.md) | Run test suites and report results. |
