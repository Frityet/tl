# LuaJIT syntax extensions

Teal accepts the [LuaJIT 3.0 syntax extensions backported to LuaJIT 2.1](https://github.com/LuaJIT/LuaJIT/issues/1476).
Use the `luajit` target to emit these extensions as native syntax. The standard targets lower them to Lua.

````sh
tl gen --check --gen-target=luajit program.tl
tl run --gen-target=luajit program.tl
````

For a project, use:

````lua
return {
   gen_target = "luajit",
}
````

Set `gen_target = "luajit"` in the compiler or environment options. You can
also call `tl.generate(ast, "luajit")`. To execute the output, use LuaJIT 2.1
with the syntax backport.

## Syntax and generated code

| Extension | Example | Generated LuaJIT code |
| --- | --- | --- |
| Bit operators | `~a`, `a & b`, `a \| b`, `a ~ b`, `a << b`, `a >> b`, `a ~>> b` | Native operators with LuaJIT's `bit.*` semantics |
| Customary operators | `!a`, `a && b`, `a \|\| b`, `a != b` | `not a`, `a and b`, `a or b`, `a ~= b` |
| Conditional expression | `condition ? yes : no` | Parenthesized native conditional |
| Nil coalescing | `value ?? fallback` | Native nil-coalescing operator |
| Safe navigation | `obj?.field`, `obj?.[key]`, `f?.(args)`, `obj?.:method?.(args)` | Native safe-navigation chain |
| Compound assignment | `a += b`, `t[key()] ..= text` | Native compound assignment |
| Continue | `if skip then continue end` | Native `continue` |
| Constant declaration | `const N: integer = 10` | `const N = 10` |
| Constant function | `const function f(): integer return 1 end` | `const function f() return 1 end` |
| Short function | `x -> x + 1`, `\|x: integer\| -> do return x + 1 end` | Ordinary `function(x) ... end` |
| Numeric separators | `1_000`, `0x_ff`, `0_b_10`, `1_2e_1` | Separators removed |

The compound operators are `+= -= *= /= %= &= |= ~= <<= >>= ~>>= ..=`.
In statement context, `a ~= b` means xor assignment. In an expression,
`a ~= b` remains inequality. Compound assignments take one target and one
expression.

A conditional evaluates only the selected branch and preserves false and nil.
Nil coalescing evaluates its left operand once. Optional calls, conditional
expressions, and nil coalescing each produce one value, including when the
selected call returns several values. A failed safe check skips the remaining
keys, method lookups, arguments, and assignment RHS. A guarded assignment
takes one target.
Compound assignment evaluates the receiver and key once. On LuaJIT,
a safe check also recognizes an FFI NULL pointer.
Parentheses end the chain. In `(obj?.field).next`, the final access always runs.

`??` has the same precedence and left associativity as `or`. Ternaries
have lower precedence and associate to the right. Parenthesize method
calls in the middle ternary branch: `condition ? (obj:method()) : default`.

## Types and scope

Short functions support all four forms:

````lua
local increment: function(integer): integer = x -> x + 1
local add = |a: integer, b: integer| -> a + b
local answer = || -> 42
local pair = || -> do return 1, 2 end
````

Place an explicit return annotation after the closing pipe and before `->`.

````lua
local answer = ||: integer -> 4
local increment = |x: integer|: integer -> x + 1
local pair = ||: (integer, string) -> do return 4, "four" end
````

The annotation supplies the return types for both expression and block bodies.
An expected function signature can still supply omitted parameter types.

Parameters can use Teal annotations between the pipes. Unannotated
parameters receive contextual types when an expected function signature
is available. Otherwise, they follow Teal's usual unannotated parameter
rules. Contextual inference includes generic callbacks, using the types of
other arguments even when supplied as literals, fields, or call results.
See [contextual parameter inference](functions.md#contextual-parameter-inference).
Omitted return types are inferred when no expected signature is available,
including unions across returns and nil for paths that fall through.
The expression form returns one expression, which may itself produce
multiple results; the block form can use an explicit return list.

Safe navigation adds nil to its result type. A further unguarded access
still needs a non-nil field type; use another `?.` for a genuinely nullable
intermediate field. Coalescing removes nil from the left-hand result while
retaining false. Ternary branches use the same narrowing facts as an if/else
and produce their combined result type. Compound assignment checks the
operator's result against the target type and respects constant writes.

`const` variables cannot be assigned again or shadowed in their scope or
an inner scope, including function parameters. A referenced table remains
mutable. These shadowing rules are stronger than Teal's existing
`local x <const>` attribute. Both `const` and `continue` remain soft keywords
and may still be ordinary variable names.

`continue` targets the innermost loop in the same function and must end its
block. In a repeat loop, it cannot jump past a declaration whose scope
extends into the until condition.

## Other targets and exclusions

The `5.1`, `5.3`, `5.4`, and `5.5` targets accept the same expression and
statement syntax. Lua 5.2 uses the `5.1` target. Extension syntax lowering
also runs with `--gen-compat=off`.

| Source | Standard Lua output |
| --- | --- |
| `condition ? yes : no`, `value ?? fallback` | A conditional function expression evaluates the chosen operand and returns its first value. |
| Safe navigation and guarded assignments | Nil checks guard the rest of the chain. Computed receivers and keys are evaluated once. |
| Compound assignments | An ordinary assignment applies the operator to the previous value. |
| `continue` | A jump to the end of the current iteration on Lua 5.3+. Lua 5.1 uses a scoped `repeat` block. An original `break` exits the loop and a `repeat` condition can see the body's locals. |
| `~>>`, `~>>=` | A signed 32-bit arithmetic right shift. The shift count is taken modulo 32 on every target. |
| Other bit operators | Lua 5.3+ uses its native integer operators. Lua 5.1 uses 32-bit operations with a built-in arithmetic fallback. |
| `const`, constant functions, arrows, `!`, `&&`, `\|\|`, `!=` | Lua declarations, functions and logical operators. Teal checks constant writes and shadowing. |
| Binary numerals and digit separators | Ordinary Lua numerals. The compiler preserves significant integer digits and converts hex floats to decimal on Lua 5.1. |

Integer literals with `LL` or `ULL` lower to ordinary Lua numbers. Lua 5.1
requires a value exactly representable as a double. Lua 5.3+ requires a value
in its signed 64-bit integer range. Signed literals retain their two's-complement
value, so `0xffffffffffffffffLL` becomes `-1`. Subsequent arithmetic and
`tostring` follow the target VM's numeric rules. Use the `luajit` target for
FFI cdata arithmetic or imaginary literals such as `2i`. A standard target
reports a compilation error for an imaginary or unrepresentable literal.

You can quote extension syntax in a macro with a standard LuaJIT compiler
host. To execute native extensions in a macro body, run the compiler on
LuaJIT with the syntax backport.

The backport does not supply bit-operator metamethods, floor division,
compound-assignment metamethods with a third `true` argument, or named
vararg parameters. LuaJIT generation rejects bit-operator metamethod use.
Teal's existing `//` and named-vararg features continue to use compatibility
lowering when compatibility generation is enabled; they are not emitted
as unsupported native syntax.
