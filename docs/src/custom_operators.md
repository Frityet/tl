# Custom operators

A macro can declare an operator using an `Operator` return annotation:

````lua
local macro (@)!(lhs: Expression, rhs: Expression): Operator<infix, multiplicative>
   return `utils.matmul($lhs, $rhs)`
end

local result = a @ b
````

Teal reads `a @ b` at multiplicative precedence, the same as `a * b`. It
expands the operator to `utils.matmul(a, b)` before type checking. Custom
operators work with all Lua targets.

## Names and symbols

The spelling goes in the parenthesized macro name and must be a non-reserved
identifier or an unused symbol or symbol sequence. Examples include `matmul`,
`cross_product`, `@`, `**`, `<=>`, `|>`, and `⊗`.

````lua
local macro (cross_product)!(lhs: Expression, rhs: Expression): Operator<infix, multiplicative>
   return `utils.cross($lhs, $rhs)`
end

local result = a cross_product b
````

Existing operators and Lua reserved keywords cannot be replaced. Teal soft
keywords such as `const`, `continue`, and `type` are available as identifier
operators in expression contexts. Whitespace,
digits within symbol spellings, mixed identifier/symbol spellings, quoting
characters, macro splice delimiters, structural delimiters, and sequences
containing the comment introducer `--` are rejected. `(` and `)` delimit the
name and cannot appear inside an operator spelling. Multi-character symbols
must be adjacent in source; the longest declared spelling wins. Identifier
operators match complete tokens, so `cross_product` never matches part of
`cross_product_other`.

## Fixity, precedence, and associativity

The first `Operator` parameter is `prefix`, `infix`, or `postfix`. Infix declarations
require exactly two `Expression` parameters; prefix and postfix declarations
require exactly one. Optional parameters, `Statement` parameters, and varargs
are not allowed in operator declarations.

````lua
local macro (squared)!(value: Expression): Operator<postfix, postfix>
   return `$value * $value`
end

local macro (negate)!(value: Expression): Operator<prefix, unary>
   return `-$value`
end

local a = 3 squared
local b = negate 4
````

The second parameter selects a binding strength. These groups are listed from
weakest to strongest:

| Group | Corresponding built-in operators |
| --- | --- |
| `conditional` | Below `or`, above the ternary `?:` expression |
| `logical_or` or `disjunction` | `or`, `\|\|`, `??` |
| `logical_and` or `conjunction` | `and`, `&&` |
| `comparison` or `relational` | `==`, `~=`, `!=`, `<`, `>`, `<=`, `>=`, `is` |
| `bitwise_or` | `\|` |
| `bitwise_xor` | Binary `~` |
| `bitwise_and` | `&` |
| `shift` | `<<`, `>>`, `~>>` |
| `pipeline` | Same strength as `shift`, with a boundary for short functions |
| `concatenation` or `concatenative` | `..` |
| `additive` | `+`, `-` |
| `multiplicative` | `*`, `/`, `//`, `%` |
| `unary` | `not`, `!`, unary `-`, `~`, `#` |
| `exponentiation` or `power` | `^` |
| `postfix` or `primary` | Calls, indexing, and field access |

Use `Operator<infix, pipeline>` for a left-associative operator that takes a
callback. When its right operand is an unparenthesized short function, the
next pipeline operator ends the function body. Comparisons, arithmetic and
logical operators stay inside the body. Parentheses, call arguments and
`do ... end` blocks can contain their own pipelines. A standalone short
function can also contain a pipeline without parentheses.

Infix operators default to left associativity, including ones in the
exponentiation group. Outside the `pipeline` group, an optional third parameter selects `left` or `right`.

````lua
local macro (**)!(lhs: Expression, rhs: Expression): Operator<infix, exponentiation, right>
   return `$lhs ^ $rhs`
end

local n = 2 ** 3 ** 2 -- 2 ** (3 ** 2)
````

A symbol may have both prefix and infix declarations. Infix and postfix
bindings for the same spelling are ambiguous and are rejected.

In expression position, the expanded expression is parenthesized, preserving
its grouping even when the expansion uses a different built-in precedence.
An operator produces one value, including when its expansion is a call
returning multiple values.

In statement position, an operator macro may return a statement or a
`statements` block, including an empty block. Statements are inserted directly
into the surrounding block, so generated locals and types are available to
following code. The `Operator` annotation describes the operator's parsing;
no additional annotation is needed to return statements.

````lua
local macro (declare)!(name: Expression): Operator<prefix, unary>
   return ```local record $name value: integer end```
end

declare Item
local item: Item = {value = 42}
````

Prefix, infix, postfix and explicit `(declare)!(Item)` invocations all support
statement expansion. Generated statements receive normal Teal type checking.
An invocation in an assignment value, argument, or other expression position
must expand to an expression. A standalone expression expansion must be a
function call, just as ordinary Lua call statements can discard their results.

If a spelling has both prefix and infix meanings, it can continue an
expression on the preceding line. Use a semicolon to establish a new statement
boundary when needed; newlines do not terminate expressions.

## Scope and macros

Declare an operator statically before using it. Macro-generated declarations
do not introduce new parsing syntax. Operator bindings are local to the block
that declares them, are inherited by nested blocks/functions, and may be
shadowed in an inner block. Duplicate declarations in the same scope are
errors. Bindings do not leak between files. Explicit `(@)!(a, b)` calls
remain available, and retain the same lexical binding as the operator.

Nested macro calls and operators expand before the enclosing macro or operator
runs. Each operand contains the expanded syntax, with the grouping set by the
parser. Macro bodies and quotes cannot invoke other macros, including custom
operators or explicit `(operator)!(...)` calls. Use ordinary helper functions
within a macro body and build the resulting AST directly or quote built-in
expressions. Supplied arguments can still be forwarded or spliced.

The returned syntax controls when operands run. Each use of a spliced
operand can evaluate it again.

Attach an operator macro to a record or interface to export it. Use a
`local macro` alias to activate the operator, even in the file that declares it.

````lua
-- matrix_operators.tl
local record Export end
macro Export.(@)!(lhs: Expression, rhs: Expression): Operator<infix, multiplicative>
   return `$lhs * $rhs`
end
return Export
````

````lua
local ops = require('matrix_operators')
local macro (@)! = ops.(@)!

local result = a @ b
````

The exported macro must carry its `Operator` annotation. Requiring a module
alone does not activate its custom operator spellings.

The `!` marker is required on declarations and both sides of imports, just as
for ordinary named macros. Explicit calls also use `!`, including
qualified calls such as `ops.(@)!(a, b)`. Bare operator macro references cannot
be used as runtime values.

An import can rename the spelling while preserving fixity and precedence:

````lua
local macro (times)! = ops.(@)!
local result = a times b
````

Operator declarations using the old `name!: Operator<'symbol', ...>` syntax are
rejected; put the spelling in `(symbol)` and remove it from `Operator<...>`.
