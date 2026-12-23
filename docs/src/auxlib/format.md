# String interpolation with `auxlib.format`

Import the `f!` macro and pass it a literal string. Put one expression in
each pair of braces. Teal checks the expressions in the caller's scope.
At runtime, each field is evaluated once, from left to right.

````teal
local format = require("auxlib.format")
local macro f! = format.f!

local product = "Notebook"
local prices = { notebook = 3.50 }
local quantity = 3
print(f!"{{{product}}} costs {prices.notebook:.2f}") -- {Notebook} costs 3.50
print(f!"Total for {quantity}: {prices.notebook * quantity:.2f}") -- Total for 3: 10.50
````

The macro accepts a subset of Lua expressions. You can combine names,
numbers, strings, booleans and `nil` with the following syntax.

- Access fields and indexes with `order.items[i + 1].name`.
- Call functions and methods with `label(order)` or `order:total(discount)`.
- Use Lua arithmetic, comparison, logical, bitwise, length and concatenation
  operators. Parentheses override the usual Lua precedence.

The same rules apply inside indexes and call arguments. Statements, table
constructors, anonymous functions, macro calls and Teal-specific operators
are rejected.

Fields use `tostring` by default, including for `nil`. Add a colon and a
`string.format` conversion for formatting, such as `{value:04d}` or
`{value:.2f}`. For a method call, put the format code after the call, as in
`{order:total(discount):.2f}`. The initial `%` is optional. Width and precision
must be literal numbers from 0 to 99.

Write `{{` and `}}` for literal braces. Quoted strings accept Lua escapes,
and long-bracket literals also work.
