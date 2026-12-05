# String interpolation with `auxlib.format`

Import `f!` and pass it a literal string. Put a variable, field or index access,
or function call in braces. Teal checks each field in the caller's scope and
evaluates it once, from left to right.

````teal
local format = require("auxlib.format")
local macro f! = format.f!

local product = "Notebook"
local prices = { notebook = 3.50 }
print(f!"{{{product}}} costs {prices.notebook:.2f}") -- {Notebook} costs 3.50
````

You can chain access and calls. For example, use `{order.items[1].name}`,
`{label(order)}`, or `{order:label()}`. Indices and call arguments can be
references or literals.
To interpolate the result of an operator, assign it to a variable first.

Fields use `tostring` by default, including for `nil`. Add a colon and a
`string.format` conversion for formatting, such as `{value:04d}` or
`{value:.2f}`. The initial `%` is optional, and width and precision must
be literal numbers from 0 to 99.

Write `{{` and `}}` for literal braces. Quoted strings accept Lua escapes,
and long-bracket literals also work.
