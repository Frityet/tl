# General operators

Import `|>` to pass a value as the first argument of a call. A chain runs left to right. Parenthesize a factory call to invoke the function it returns.

````teal
local macro (|>)! = require("auxlib.operators").(|>)!
local macro (from)! = require("auxlib.operators").(from)!

local root = 64 |> math.sqrt -- 8
local size = {width = 3, height = 4};
{width as w, height} from size
print(w * height) -- 12
````

A `from` binding evaluates its source once and binds the named fields to const locals. Use `as` for an alias. End the preceding statement with a semicolon if it could take the opening brace as a call argument.

Use the built-in `value ?? fallback` for nil coalescing. It evaluates the left operand once, preserves false, and evaluates the fallback only when the left operand is nil. It has the precedence of `or`. [LuaJIT extensions](../luajit_extensions.md)
