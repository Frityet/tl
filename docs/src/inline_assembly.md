# Inline assembly with `asm!`

Use an `asm! { ... }` block as an integer expression or a standalone statement.
The instructions are part of the Teal source. Prefix a Teal variable with
`$` or wrap an expression in `$(...)`.

On x64, this function returns 42 for `add(19, 22)`.

````lua
local function add(x: integer, y: integer): integer
   return asm! {
      mov eax, $x
      add eax, $(y + 1)
   }
end

print(add(19, 22))
````

On arm64, use the same function signature with this body.

````lua
return asm! {
   add w2, $x, $(y + 1)
   out w2
}
````

## Build and run

Install LuaJIT 2.1 with FFI and a C compiler. From the Teal checkout, build
the optional encoder once using the `dynasm` directory of a LuaJIT source
checkout. A binary LuaJIT installation alone usually omits that directory.

````sh
git clone --depth 1 --branch v2.1 https://github.com/LuaJIT/LuaJIT.git _temp/LuaJIT
make dynasm DYNASM_DIR=_temp/LuaJIT/dynasm
./tl run --gen-target=luajit add.tl
busted spec/lang/macro/asm_spec.lua
````

The build puts the preprocessor and encoder under `teal/dynasm/`.
The compiler looks for them on the Lua module path. The normal compiler
build and programs without assembly do not need DynASM.

## Instructions and operands

- Separate instructions with newlines or semicolons. Use Teal `--` comments.
- Use DynASM syntax for the compilation host. Write `42` on x64 or `#42`
  on arm64 for an immediate integer.
- Teal checks inputs as integers. Each distinct `$name` gets one register.
  Each `$(expression)` gets a fresh register and supplies just its first value.
  All inputs are evaluated once in first-use order before the block runs,
  including inputs in branches the native code skips.
- Inputs and the result cross the call boundary as signed 32-bit C integers.
  Only the low 32 bits of an integer input are passed.
- A final `out` selects a 32-bit result register. The macro copies it to the
  default result register and appends `ret`. You can write `ret` yourself
  when the result is already in the default register.
- Use local labels `1:` through `9:` on their own lines. Branch to the next
  definition with `>1` or the previous definition with `<1`. Directives,
  external symbols, absolute label addresses and C expressions are unsupported.

| Host | Input registers in order | Default result |
| --- | --- | --- |
| x64 Linux or macOS | `edi`, `esi`, `edx`, `ecx`, `r8d`, `r9d` | `eax` |
| arm64 Linux or macOS | `w0` through `w7` | `w0` |

Inputs refer to the live registers listed above. Writing one of those
registers changes what later references read. On arm64 the first input
and default result share `w0`.

For example, this x64 block uses a forward branch to skip the negation
when the input is nonnegative.

````lua
local x = -42
local magnitude = asm! {
   mov eax, $x
   test eax, eax
   jge >1
   neg eax
   1:
}
print(magnitude) -- 42
````

## Execution

The compiler runs LuaJIT's DynASM preprocessor, links local branches and
encodes machine code during expansion. Generated Lua calls the block as a
native function via LuaJIT FFI. When deploying generated Lua, put
`teal/asm.lua` on the module path and run on the same OS and architecture
with the required CPU features. The runtime caches code by bytes and
argument count. It writes each new mapping, then switches it to read and
execute permissions. A host that forbids executable mappings will reject it.

**Use trusted assembly only.** Keep the stack balanced, preserve the
platform ABI's callee-saved registers and ensure every path returns.
Teal does not check register liveness, memory accesses, or the behavior
of native instructions. A mistake can crash the process.
