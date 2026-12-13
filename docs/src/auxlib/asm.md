# Inline assembly with `auxlib.asm`

Import `asm!` like any other attached macro. Write each instruction as a
Teal call. Inside the macro, bare names denote registers or local labels.
Wrap a Teal expression in `input(...)` to pass its value to the block.

This x64 program prints 42.

````lua
local macro asm! = require("auxlib.asm").asm!

local function sum(x: integer, y: integer): integer
   return asm! {
      mov(eax, input(x)),
      add(eax, input(y + 1)),
   }
end

print(sum(19, 22))
````

On arm64, use the following function body with the same macro import.

````lua
return asm! {
   add(w2, input(x), input(y + 1)),
   out(w2),
}
````

## Build and run

Install LuaJIT 2.1 with FFI and a C compiler. From a Teal checkout, build
the optional encoder once using the `dynasm` directory of a LuaJIT source
checkout. A binary installation usually omits that directory.

````sh
git clone --depth 1 --branch v2.1 https://github.com/LuaJIT/LuaJIT.git _temp/LuaJIT
make dynasm DYNASM_DIR=_temp/LuaJIT/dynasm
./tl run --gen-target=luajit sum.tl
busted extras/auxlib/tests/asm_spec.lua
````

The target places the preprocessor and encoder in `extras/auxlib/dynasm/`.
The CLI includes `extras` on its Lua module path. API users should add
`./extras/?.lua` to `package.path` before compiling.

## Block form

You can also use a statement argument with Teal labels and a final
`return`. This x64 example branches over the negation for nonnegative values.

````lua
local macro asm! = require("auxlib.asm").asm!

local x = -42
local magnitude = asm!(do
   mov(eax, input(x))
   test(eax, eax)
   jge(done)
   neg(eax)
   ::done::
   return eax
end)
print(magnitude) -- 42
````

- In table form, use `label(done)` to define a label and `out(eax)` to
  select a result. The macro resolves up to nine local labels in either
  direction.
- Use integer literals for immediate operands, including on arm64.
  For instruction names that are Teal keywords, write `and_`, `or_` or `not_`.
- The macro collects inputs in first-use order. Repeating `input(x)` for a
  simple variable reuses its register. Each computed input gets its own
  register and contributes only its first value. All inputs are evaluated
  before the native call, including those in branches the code skips.
- Teal checks the inputs and the result as integers. The native call passes
  signed 32-bit C integers. The macro copies a selected result register to
  the default return register and appends `ret` unless already present.
- The DSL supports register operands, integer immediates, local branches
  and Teal inputs. It does not accept raw strings, DynASM directives,
  memory operands, C expressions or external symbols.

| Host | Input registers in order | Default result |
| --- | --- | --- |
| x64 Linux or macOS | `edi`, `esi`, `edx`, `ecx`, `r8d`, `r9d` | `eax` |
| arm64 Linux or macOS | `w0` through `w7` | `w0` |

Inputs refer to live registers. Writing one of those registers changes what
later references read. On arm64 the first input and default result share `w0`.

## Execution

The macro uses the compiler host's `require` to load `auxlib.asm_backend`.
DynASM assembles and links the instructions during expansion. The generated
Lua calls `auxlib.asm.run` with the encoded bytes and input expressions.
Deploy `extras/auxlib/asm.lua` on the runtime module path and run on the
same OS and architecture with the required CPU features. The generated
program can run without DynASM or a C compiler.

The runtime caches native functions by bytes and argument count. It writes
each new mapping, then switches it to read and execute permissions. A host
that forbids executable mappings will reject it.

**Use trusted assembly only.** Keep the stack balanced, preserve the
platform ABI's callee-saved registers and ensure every path returns.
Teal cannot check register liveness or native memory accesses. Incorrect
assembly can crash the process.
