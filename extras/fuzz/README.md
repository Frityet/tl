# Teal compiler fuzzer

Run the fuzzer from the repository root on macOS or Linux with LuaJIT.

````sh
make fuzz-smoke
luajit extras/fuzz/fuzz.lua --seed 20261105 --cases 10000 --jobs 4
````

`--cases` counts source programs. The default targets are Lua 5.1 and 5.3.
Use `--targets` to select other targets. Use `--lua` to select the LuaJIT
executable for compiler workers. The run exits with a nonzero status if a
case fails. Set `--stop-on-failure` to stop after the first failure.

Use `--seconds` to stop submitting cases after a time limit. Workers that
are already running can finish within their own timeouts.

## Choose input and targets

Pass `--corpus PATH` for each file or directory to add to the input corpus.
Pass `--reference-root OTHER_CHECKOUT` to compare whether two compiler
checkouts accept the same input. Intentional language differences can also
cause a comparison to fail.

Use `--profile tl-ng` to test this fork's syntax:

````sh
luajit extras/fuzz/fuzz.lua --profile tl-ng --targets 5.1,luajit --cases 1000
````

To execute generated code for the `luajit` target, pass a LuaJIT executable
with the [syntax backport](../../docs/src/luajit_extensions.md) to `--lua`.
Workers check generated code for every selected target. The `executed`
field shows whether a worker also ran the code.

Use trusted corpora and compiler checkouts. The compiler can execute macros
in input files.

## Read results and replay a failure

By default, the fuzzer writes the log to `_temp/fuzz/results.jsonl` and the
summary to `_temp/fuzz/summary.json`. Keep the failing `.tl` file and its
adjacent `.json` file from `_temp/fuzz/failures/`. Use a separate
`--output` directory for each run to keep its log and summary.

````sh
luajit extras/fuzz/fuzz.lua --replay path/to/failure.tl
luajit extras/fuzz/fuzz.lua --replay path/to/failure.tl --minimize \
  --minimize-attempts 100 --minimize-seconds 60 --output _temp/reduced
````

Replay reads the saved target and expected result. Pass options such as
`--root`, `--lua`, and `--timeout` to choose the compiler and limits for the
new run. Keep the original input because a seed can produce different input
after the generator changes.

Use `--minimize` to try to shorten a failing input. The fuzzer writes
minimized files separately. Inputs with a saved expected numeric result
cannot be minimized.
