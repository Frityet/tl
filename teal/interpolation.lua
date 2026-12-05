local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local assert = _tl_compat and _tl_compat.assert or assert; local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local math = _tl_compat and _tl_compat.math or math; local pcall = _tl_compat and _tl_compat.pcall or pcall; local string = _tl_compat and _tl_compat.string or string; local table = _tl_compat and _tl_compat.table or table
local block = require("teal.block")


local B = block.BLOCK_INDEXES
local lexer = require("teal.lexer")

local interpolation = {}


function interpolation.expand(template)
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
      local escapes = { a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v",
      ["\\"] = "\\", ['"'] = '"', ["'"] = "'", }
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
               table.insert(result, string.char(assert(tonumber(text:sub(index + 1, index + 2), 16))))
               index = index + 3
            elseif escape == "u" then
               local digits = assert(text:sub(index):match("^u{(%x+)}"), "f!: invalid Unicode escape")
               table.insert(result, utf8_character(assert(tonumber(digits, 16))))
               index = index + #digits + 3
            elseif escape:match("%d") then
               local digits = text:sub(index):match("^%d%d?%d?")
               table.insert(result, string.char(assert(tonumber(digits))))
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

   local function at(kind, tk)
      return { kind = kind, tk = tk, f = template.f, y = template.y, x = template.x }
   end
   local function literal(text)
      return at("string", string.format("%q", text))
   end
   local function binary(kind, tk, left, right)
      local result = at(kind, tk)
      result[B.OP.E1] = left
      result[B.OP.E2] = right
      return result
   end
   local function call(callee, arguments)
      local args = at("expression_list", "(")
      for i, argument in ipairs(arguments) do args[i] = argument end
      return binary("op_funcall", "(", callee, args)
   end

   local function read_field(source)
      local tokens, errs = lexer.lex(source, template.f)
      if #errs > 0 then error("f!: " .. errs[1].msg, 0) end
      local index = 1
      local function consume(tk)
         if tokens[index].tk ~= tk then return false end
         index = index + 1
         return true
      end
      local function expect(tk)
         if not consume(tk) then error("f!: expected '" .. tk .. "' in interpolation field", 0) end
      end
      local function name()
         local token = tokens[index]
         if token.kind ~= "identifier" then error("f!: expected a name in interpolation field", 0) end
         index = index + 1
         return at("identifier", token.tk)
      end
      local function scalar()
         local token = tokens[index]
         if token.kind == "string" or token.kind == "integer" or token.kind == "number" then
            index = index + 1
            return at(token.kind, token.tk)
         elseif token.tk == "true" or token.tk == "false" then
            index = index + 1
            return at("boolean", token.tk)
         elseif consume("nil") then
            return at("nil", "nil")
         elseif token.tk == "-" and (tokens[index + 1].kind == "integer" or tokens[index + 1].kind == "number") then
            local number = tokens[index + 1]
            index = index + 2
            local result = at("op_unm", "-")
            result[B.OP.E1] = at(number.kind, number.tk)
            return result
         end
      end

      local reference
      local function argument()
         return scalar() or reference()
      end
      local function arguments()
         local args = {}
         if not consume(")") then
            repeat
               table.insert(args, argument())
            until not consume(",")
            expect(")")
         end
         return args
      end
      reference = function()
         local result = name()
         while true do
            if consume(".") then
               result = binary("op_dot", ".", result, name())
            elseif consume("[") then
               result = binary("op_index", "[", result, argument())
               expect("]")
            elseif consume("(") then
               result = call(result, arguments())
            elseif consume(":") then
               local method = binary("op_colon", ":", result, name())
               expect("(")
               result = call(method, arguments())
            else
               return result
            end
         end
      end

      local result = reference()
      if tokens[index].kind ~= "$EOF$" then
         error("f!: expected a name, access, or call in interpolation field", 0)
      end
      return result
   end

   local text = decode_literal(template.tk)
   local pieces = {}
   local pending = {}
   local format_parts = {}
   local format_arguments = {}
   local uses_format = false
   local function flush()
      if #pending > 0 then
         local part = table.concat(pending)
         table.insert(pieces, literal(part))
         table.insert(format_parts, (part:gsub("%%", "%%%%")))
         pending = {}
      end
   end

   local function skip_quote(index)
      local quote = text:sub(index, index)
      index = index + 1
      while index <= #text do
         local char = text:sub(index, index)
         if char == "\\" then index = index + 2
         elseif char == quote then return index + 1
         else index = index + 1 end
      end
      error("f!: unterminated string in interpolation field", 0)
   end
   local function skip_long(index)
      local equals = text:sub(index):match("^%[(=*)%[")
      if equals == nil then return nil end
      local closing = "]" .. equals .. "]"
      local finish = text:find(closing, index + #equals + 2, true)
      assert(finish, "f!: unterminated long string in interpolation field")
      return finish + #closing
   end
   local function scan_field(index)
      local start = index
      while index <= #text do
         local char = text:sub(index, index)
         local long_end = char == "[" and skip_long(index)
         if char == '"' or char == "'" then
            index = skip_quote(index)
         elseif long_end then
            index = long_end
         elseif char == "}" then
            return text:sub(start, index - 1), nil, index + 1
         elseif char == ":" and not text:match("^:%s*[%a_][%w_]*%s*%(", index) then
            local finish = text:find("}", index + 1, true)
            assert(finish, "f!: unmatched '{'")
            return text:sub(start, index - 1), text:sub(index + 1, finish - 1), finish + 1
         else
            index = index + 1
         end
      end
      error("f!: unmatched '{'", 0)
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

   local index = 1
   while index <= #text do
      local char, pair = text:sub(index, index), text:sub(index, index + 1)
      if pair == "{{" or pair == "}}" then
         table.insert(pending, char); index = index + 2
      elseif char == "{" then
         flush()
         local source, spec, finish = scan_field(index + 1)
         source = source:match("^%s*(.-)%s*$")
         assert(source ~= "", "f!: empty interpolation field")
         local expression = at("paren", "(")
         expression[B.PAREN.EXP] = read_field(source)
         local format = format_specifier(spec)
         if format then uses_format = true end
         local argument = format and expression or call(at("identifier", "tostring"), { expression })
         table.insert(pieces, argument)
         table.insert(format_parts, format or "%s")
         table.insert(format_arguments, argument)
         index = finish
      elseif char == "}" then
         error("f!: unmatched '}' (use '}}' for a literal brace)", 0)
      else
         table.insert(pending, char); index = index + 1
      end
   end
   flush()
   if #format_arguments == 0 then return pieces[1] or literal("") end
   if uses_format then
      table.insert(format_arguments, 1, literal(table.concat(format_parts)))
      local callee = binary("op_dot", ".", at("identifier", "string"), at("identifier", "format"))
      return call(callee, format_arguments)
   end
   local result = pieces[#pieces]
   for i = #pieces - 1, 1, -1 do
      result = binary("op_concat", "..", pieces[i], result)
   end
   return result
end

return interpolation
