--#pragma strict_nil on

--- Provide a macro for string interpolation and Lua format codes.
local record Format end

--- Interpolate a literal string. Put a name, access, or call in braces.
--- The macro checks fields in the caller's scope. It evaluates each
--- field once, from left to right.
---
--- ```teal
--- local name = "Ada"
--- local price = 12.345
--- local message = f!"Hello {name}, price {price:.2f}" -- Hello Ada, price 12.35
--- ```
---
--- Write `{{` and `}}` for literal braces. Use Lua string escapes or long
--- brackets. Indices and call arguments can include literal values.
--- A field without a format code uses `tostring`, including for nil.
---
--- Append a format code after a colon, as in `{value:04d}` or `{value:08x}`.
--- The code uses one `string.format` conversion and can start with `%`.
--- Use literal numbers from 0 to 99 for width and precision.
--- The macro joins plain fields with concatenation. If a field has a format
--- code, the macro uses one `string.format` call for the template.
--- @param template Literal string with optional interpolation fields.
--- @return An expression that gives one string.
macro Format.f!(template: Expression): Expression
   -- The compiler supplies the expansion for this exported macro.
   error("f!: interpolation requires compiler support", 0)
end

return Format
