--#pragma strict_nil on

--- Provide a macro for string interpolation and Lua format codes.
local record Format end

--- Interpolate a literal string. Put a Lua expression in braces.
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
--- brackets. Fields support names, scalar literals, parentheses, indexing,
--- function and method calls, and standard Lua operators. For example,
--- use `{items[i + 1]}` or `{cart:total() * rate:.2f}`.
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
   assert(template.kind == "string", "f!: expected a literal string")

   local function utf8_character(code)
      assert(code <= 0x10ffff and not (code >= 0xd800 and code <= 0xdfff), "f!: invalid Unicode escape")
      if code < 0x80 then return string.char(code) end
      if code < 0x800 then return string.char(0xc0 + math.floor(code / 64), 0x80 + code % 64) end
      if code < 0x10000 then
         return string.char(0xe0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
      end
      return string.char(0xf0 + math.floor(code / 262144), 0x80 + math.floor(code / 4096) % 64,
         0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
   end

   local function decode_literal(raw)
      local opening = raw:match("^%[=*%[")
      if opening then
         local text = raw:sub(#opening + 1, -#opening - 1):gsub("\r\n", "\n"):gsub("\r", "\n")
         return text:sub(1, 1) == "\n" and text:sub(2) or text
      end
      local text = raw:sub(2, -2)
      local escapes = {a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v",
         ["\\"] = "\\", ['"'] = '"', ["'"] = "'"}
      local result, index = {}, 1
      while index <= #text do
         local char = text:sub(index, index)
         if char ~= "\\" then
            table.insert(result, char)
            index = index + 1
         else
            index = index + 1
            local escape = text:sub(index, index)
            if escapes[escape] then
               table.insert(result, escapes[escape]); index = index + 1
            elseif escape == "z" then
               index = index + 1
               while text:sub(index, index):match("%s") do index = index + 1 end
            elseif escape == "x" then
               local digits = assert(text:match("^x(%x%x)", index), "f!: invalid hexadecimal escape")
               table.insert(result, string.char(tonumber(digits, 16)))
               index = index + 3
            elseif escape == "u" then
               local digits = assert(text:match("^u{(%x+)}", index), "f!: invalid Unicode escape")
               table.insert(result, utf8_character(assert(tonumber(digits, 16))))
               index = index + #digits + 3
            elseif escape:match("%d") then
               local digits = text:match("^%d%d?%d?", index)
               assert(tonumber(digits) <= 255, "f!: invalid decimal escape")
               table.insert(result, string.char(tonumber(digits)))
               index = index + #digits
            elseif escape == "\n" or escape == "\r" then
               table.insert(result, "\n")
               index = index + (text:sub(index, index + 1) == "\r\n" and 2 or 1)
            else
               error("f!: invalid string escape", 0)
            end
         end
      end
      return table.concat(result)
   end

   local B = BLOCK_INDEXES
   local function node(kind, tk)
      local result = block(kind)
      result.tk = tk
      return result
   end
   local function op(kind, tk, left, right)
      local result = node(kind, tk)
      result[B.OP.E1] = left
      result[B.OP.E2] = right
      return result
   end
   local function call(callee, arguments)
      local args = node("expression_list", "(")
      for i, argument in ipairs(arguments) do args[i] = argument end
      return op("op_funcall", "(", callee, args)
   end

   local text = decode_literal(template.tk)
   local index = 1
   local keywords = {}
   for word in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%S+") do
      keywords[word] = true
   end

   -- Only Lua operators are allowed. Each binary entry gives the block kind
   -- and precedence. Unary operators bind just below exponentiation.
   local unary = { ["not"] = "op_not", ["#"] = "op_len", ["-"] = "op_unm", ["~"] = "op_bnot" }
   local binary = {
      ["or"] = {"op_or", 1}, ["and"] = {"op_and", 2},
      ["<"] = {"op_lt", 3}, [">"] = {"op_gt", 3}, ["<="] = {"op_le", 3}, [">="] = {"op_ge", 3},
      ["~="] = {"op_ne", 3}, ["=="] = {"op_eq", 3},
      ["|"] = {"op_bor", 4}, ["~"] = {"op_bxor", 5}, ["&"] = {"op_band", 6},
      ["<<"] = {"op_shl", 7}, [">>"] = {"op_shr", 7},
      [".."] = {"op_concat", 8},
      ["+"] = {"op_add", 9}, ["-"] = {"op_sub", 9},
      ["*"] = {"op_mul", 10}, ["/"] = {"op_div", 10}, ["//"] = {"op_idiv", 10}, ["%"] = {"op_mod", 10},
      ["^"] = {"op_pow", 12},
   }

   -- Read one field token at a time. Stop at a format colon or closing brace
   -- so the rest of the template is never interpreted as an expression.
   local tk, kind
   local function advance()
      index = text:match("^%s*()", index)
      local char = text:sub(index, index)
      assert(char ~= "", "f!: unmatched '{'")
      local start = index
      local opening = char == "[" and text:match("^%[=*%[", index)
      if opening then
         local closing = opening:gsub("%[", "]")
         local finish = text:find(closing, index + #opening, true)
         assert(finish, "f!: unterminated long string in interpolation field")
         index = finish + #closing
         kind = "string"
      elseif char == '"' or char == "'" then
         index = index + 1
         while text:sub(index, index) ~= char do
            assert(index <= #text, "f!: unterminated string in interpolation field")
            index = index + (text:sub(index, index) == "\\" and 2 or 1)
         end
         index = index + 1
         kind = "string"
      elseif char:match("[%a_]") then
         index = text:match("^[%w_]+()", index)
         kind = keywords[text:sub(start, index - 1)] and "keyword" or "identifier"
      elseif char:match("%d") or text:match("^%.%d", index) then
         local hex = text:match("^0[xX]", index)
         index = text:match(hex and "^0[xX]%x*()" or "^%d*()", index)
         local fraction = text:match(hex and "^%.%x*()" or "^%.%d*()", index)
         local exponent = text:match(hex and "^[pP][+-]?%d+()" or "^[eE][+-]?%d+()", fraction or index)
         kind = (exponent or fraction) and "number" or "integer"
         index = exponent or fraction or index
         assert(tonumber(text:sub(start, index - 1)), "f!: invalid number in interpolation field")
      else
         local pair = text:sub(index, index + 1)
         assert(pair ~= "--", "f!: comments are not allowed in interpolation fields")
         index = index + (binary[pair] and 2 or 1)
         kind = "symbol"
      end
      tk = text:sub(start, index - 1)
   end

   local function consume(token)
      if tk ~= token then return false end
      advance()
      return true
   end
   local function expect_token(token)
      if not consume(token) then error("f!: expected '" .. token .. "' in interpolation field", 0) end
   end
   local function name()
      assert(kind == "identifier", "f!: expected a name in interpolation field")
      local result = node("identifier", tk)
      advance()
      return result
   end

   local expression
   local function arguments()
      expect_token("(")
      local args = {}
      if not consume(")") then
         repeat
            table.insert(args, expression(1))
         until not consume(",")
         expect_token(")")
      end
      return args
   end
   local function primary()
      local result
      if consume("(") then
         result = node("paren", "(")
         result[B.PAREN.EXP] = expression(1)
         expect_token(")")
      elseif kind == "identifier" then
         result = name()
      else
         if kind == "string" then
            result = to_block(decode_literal(tk))
         elseif kind == "number" or kind == "integer" then
            result = node(kind, tk)
         elseif tk == "true" or tk == "false" then
            result = node("boolean", tk)
         elseif tk == "nil" then
            result = to_block(nil)
         else
            error("f!: expected an expression in interpolation field", 0)
         end
         advance()
         return result
      end
      while true do
         if consume(".") then
            result = op("op_dot", ".", result, name())
         elseif consume("[") then
            result = op("op_index", "[", result, expression(1))
            expect_token("]")
         elseif tk == "(" then
            result = call(result, arguments())
         elseif tk == ":" and text:match("^%s*[%a_][%w_]*%s*%(", index) then
            advance()
            local method = op("op_colon", ":", result, name())
            result = call(method, arguments())
         else
            return result
         end
      end
   end

   expression = function(minimum)
      local result
      if unary[tk] then
         local operator = tk
         advance()
         local operand = expression(11)
         -- Keep two negations from turning into a Lua line comment.
         if operator == "-" and operand.kind == "op_unm" then operand = `($operand)` end
         result = op(unary[operator], operator, operand)
      else
         result = primary()
      end
      while binary[tk] and binary[tk][2] >= minimum do
         local operator, info = tk, binary[tk]
         advance()
         local right_assoc = operator == "^" or operator == ".."
         result = op(info[1], operator, result, expression(info[2] + (right_assoc and 0 or 1)))
      end
      return result
   end

   local function read_field()
      advance()
      assert(tk ~= "}" and tk ~= ":", "f!: empty interpolation field")
      local value = node("paren", "(")
      value[B.PAREN.EXP] = expression(1)
      if tk == ":" then
         local finish = text:find("}", index, true)
         assert(finish, "f!: unmatched '{'")
         local spec = text:sub(index, finish - 1)
         index = finish + 1
         return value, spec
      end
      assert(tk == "}", "f!: unexpected '" .. tk .. "' in interpolation field")
      return value
   end

   local pieces = {}
   local pending = {}
   local format_parts = {}
   local format_arguments = {}
   local uses_format = false
   local function flush()
      if #pending > 0 then
         local part = table.concat(pending)
         table.insert(pieces, to_block(part))
         table.insert(format_parts, (part:gsub("%%", "%%%%")))
         pending = {}
      end
   end

   local function format_specifier(spec)
      if not spec or spec == "" then return nil end
      if spec:sub(1, 1) == "%" then spec = spec:sub(2) end
      local flags, width, precision, conversion = spec:match("^([%-%+ #0]*)(%d*)(%.?%d*)([cdiouxXeEfgGaAqs])$")
      assert(flags, "f!: invalid format specifier '" .. spec .. "'")
      assert(#width <= 2 and (#precision == 0 or (precision:match("^%.%d+$") and #precision <= 3)),
         "f!: format width and precision must be between 0 and 99")
      local format = "%" .. spec
      local sample = (conversion == "s" or conversion == "q") and "" or 0
      local valid, err = pcall(string.format, format, sample)
      assert(valid, "f!: invalid format specifier: " .. tostring(err))
      return format
   end

   while index <= #text do
      local char, pair = text:sub(index, index), text:sub(index, index + 1)
      if pair == "{{" or pair == "}}" then
         table.insert(pending, char); index = index + 2
      elseif char == "{" then
         flush()
         index = index + 1
         local value, spec = read_field()
         local format = format_specifier(spec)
         if format then uses_format = true end
         local argument = format and value or `tostring($value)`
         table.insert(pieces, argument)
         table.insert(format_parts, format or "%s")
         table.insert(format_arguments, argument)
      elseif char == "}" then
         error("f!: unmatched '}' (use '}}' for a literal brace)", 0)
      else
         table.insert(pending, char); index = index + 1
      end
   end
   flush()
   if #format_arguments == 0 then return pieces[1] or to_block("") end
   if uses_format then
      table.insert(format_arguments, 1, to_block(table.concat(format_parts)))
      return call(`string.format`, format_arguments)
   end
   local result = pieces[#pieces]
   for i = #pieces - 1, 1, -1 do
      result = op("op_concat", "..", pieces[i], result)
   end
   return result
end

return Format
