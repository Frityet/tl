local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local assert = _tl_compat and _tl_compat.assert or assert; local coroutine = _tl_compat and _tl_compat.coroutine or coroutine; local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local load = _tl_compat and _tl_compat.load or load; local math = _tl_compat and _tl_compat.math or math; local os = _tl_compat and _tl_compat.os or os; local pairs = _tl_compat and _tl_compat.pairs or pairs; local pcall = _tl_compat and _tl_compat.pcall or pcall; local rawlen = _tl_compat and _tl_compat.rawlen or rawlen; local string = _tl_compat and _tl_compat.string or string; local table = _tl_compat and _tl_compat.table or table; local _tl_table_unpack = unpack or table.unpack; local type = type; local utf8 = _tl_compat and _tl_compat.utf8 or utf8; local xpcall = _tl_compat and _tl_compat.xpcall or xpcall
local block = require("teal.block")



local BLOCK_INDEXES = block.BLOCK_INDEXES
local child_limit = block.child_limit
local protected_call = pcall

local errors = require("teal.errors")


local ast = require("teal.ast")
local string_contents = require("teal.lexer").string_contents




local macro_gen_target = ((_G).jit and load("return true ? 1 : 2", "=(syntax probe)", "t")) and "luajit" or "5.1"

local macro_eval = {}





























local function clone_value(v, splice_name, keep_positions)
   if type(v) ~= "table" or not v.kind then
      local subject = splice_name and ("macro splice '$" .. splice_name .. "'") or "macro clone"
      error(subject .. " expected a Block, got " .. type(v), 0)
   end
   local out = {
      kind = v.kind,
      f = v.f,
      y = v.y,
      x = v.x,
      tk = v.tk,
      yend = v.yend,
      xend = v.xend,
   }
   block.copy_source_range(v, out)
   if keep_positions and keep_positions[v] then
      keep_positions[out] = true
   end
   for idx = 1, child_limit(v) do
      local child = v[idx]
      if child then out[idx] = clone_value(child, nil, keep_positions) end
   end
   return setmetatable(out, block.metatable)
end





















local compiled_macros = {}
local compiled_macro_keys = {}
local compiled_macro_slot = 0
local compiled_macro_bytes = 0
local COMPILED_MACRO_SLOTS = 1024
local COMPILED_MACRO_BYTES = 8 * 1024 * 1024

local function same_macro_syntax(a, b)
   if not a or not b then return not a and not b end
   if a.kind ~= b.kind or a.tk ~= b.tk or a.f ~= b.f or
      a.y ~= b.y or a.x ~= b.x or a.yend ~= b.yend or a.xend ~= b.xend then
      return false
   end
   local count = 0
   for key, child in pairs(a) do
      if math.type(key) == "integer" and child.kind ~= nil then
         if not same_macro_syntax(child, b[key]) then return false end
         count = count + 1
      end
   end
   return count == b.child_count
end

local function snapshot_macro(b)
   local copy = {
      kind = b.kind, tk = b.tk, f = b.f, y = b.y, x = b.x,
      yend = b.yend, xend = b.xend, child_count = 0,
   }

   local size = 256 + #(b.tk or "") + #(b.f or "")


   for key, child in pairs(b) do
      if math.type(key) == "integer" and child.kind ~= nil then
         local child_copy, child_size = snapshot_macro(child)
         copy[key] = child_copy
         copy.child_count = copy.child_count + 1
         size = size + child_size + 32
      end
   end
   return copy, size
end

local function cache_compiled_macro(key, syntax, bytecode, size)
   size = size + #key + #bytecode
   if size > COMPILED_MACRO_BYTES then return end
   local old = compiled_macros[key]
   if old then
      compiled_macro_bytes = compiled_macro_bytes - old.size
      compiled_macro_keys[old.slot] = nil
      compiled_macros[key] = nil
   end
   repeat
      compiled_macro_slot = compiled_macro_slot % COMPILED_MACRO_SLOTS + 1
      local evicted_key = compiled_macro_keys[compiled_macro_slot]
      if evicted_key then
         compiled_macro_bytes = compiled_macro_bytes - compiled_macros[evicted_key].size
         compiled_macros[evicted_key] = nil
         compiled_macro_keys[compiled_macro_slot] = nil
      end
   until compiled_macro_bytes + size <= COMPILED_MACRO_BYTES
   compiled_macros[key] = { syntax = syntax, bytecode = bytecode, size = size, slot = compiled_macro_slot }
   compiled_macro_keys[compiled_macro_slot] = key
   compiled_macro_bytes = compiled_macro_bytes + size
end

local function reanchor_block_positions(b, where_y, where_x,
   seen_blocks, keep_positions)
   if seen_blocks[b] then
      return
   end
   seen_blocks[b] = true
   if not getmetatable(b) then setmetatable(b, block.metatable) end

   if not (keep_positions and keep_positions[b]) then
      if where_y then
         b.y = where_y
         b.yend = where_y
      end
      if where_x then
         b.x = where_x
         b.xend = where_x
      end
   end

   for idx = 1, child_limit(b) do
      local child = b[idx]
      if child then reanchor_block_positions(child, where_y, where_x, seen_blocks, keep_positions) end
   end
end

local function remember_blocks(b, blocks)
   if blocks[b] then return end
   blocks[b] = true
   if not getmetatable(b) then setmetatable(b, block.metatable) end
   for key, child in pairs(b) do
      if math.type(key) == "integer" and child.kind ~= nil then remember_blocks(child, blocks) end
   end
end

local function propagate_kept(b, keep_positions, prev_keep, seen)
   if seen[b] then return end
   seen[b] = true
   if keep_positions[b] then
      prev_keep[b] = true
   end
   for idx = 1, child_limit(b) do
      local child = b[idx]
      if child then propagate_kept(child, keep_positions, prev_keep, seen) end
   end
end

local function path_block_to_string(node)
   if not node then
      return nil
   end
   if node.kind == "identifier" then
      return node.tk
   elseif node.kind == "op_dot" then
      local lhs = path_block_to_string(node[BLOCK_INDEXES.OP.E1])
      local rhs = node[BLOCK_INDEXES.OP.E2]
      if lhs and rhs and rhs.kind == "identifier" then
         return lhs .. "." .. rhs.tk
      end
   end
   return nil
end

local function macro_target_key(node)
   if not node then
      return nil, false
   end
   if node.kind == "paren" then
      return macro_target_key(node[BLOCK_INDEXES.PAREN.EXP])
   end
   if node.kind == "identifier" then
      return node.tk, false
   end
   if node.kind == "op_dot" then
      local lhs, has_colon = macro_target_key(node[BLOCK_INDEXES.OP.E1])
      local rhs = node[BLOCK_INDEXES.OP.E2]
      if lhs and rhs and rhs.kind == "identifier" then
         return lhs .. "." .. rhs.tk, has_colon
      end
      return nil, has_colon
   end
   if node.kind == "op_colon" then
      return nil, true
   end
   return nil, false
end

local function require_call_module_name(n)
   if not n then
      return nil
   end
   if n.kind == "op_dot" then
      return require_call_module_name(n[BLOCK_INDEXES.OP.E1])
   elseif n.kind == "op_funcall" and
      n[BLOCK_INDEXES.OP.E1] and n[BLOCK_INDEXES.OP.E1].kind == "identifier" and n[BLOCK_INDEXES.OP.E1].tk == "require" and
      n[BLOCK_INDEXES.OP.E2] and n[BLOCK_INDEXES.OP.E2].kind == "expression_list" and #n[BLOCK_INDEXES.OP.E2] == 1 and
      n[BLOCK_INDEXES.OP.E2][1] and
      n[BLOCK_INDEXES.OP.E2][1].kind == "string" and
      n[BLOCK_INDEXES.OP.E2][1].tk then

      return string_contents(n[BLOCK_INDEXES.OP.E2][1].tk)
   end
   return nil
end

local host_min_integer = rawget(math, "mininteger")

local function number_block(value, make)
   local paren
   local number
   local native_integer = host_min_integer and math.type(value) == "integer"
   if value ~= value or value == math.huge or value == -math.huge then
      paren = make("paren", "(")
      number = make("op_div", "/")
      local numerator = value ~= value and 0 or value < 0 and -1 or 1
      number[BLOCK_INDEXES.OP.E1] = number_block(numerator, make)
      number[BLOCK_INDEXES.OP.E2] = make("integer", "0")
   elseif native_integer and value == host_min_integer then

      paren = make("paren", "(")
      number = make("op_sub", "-")
      number[BLOCK_INDEXES.OP.E1] = number_block(value + 1, make)
      number[BLOCK_INDEXES.OP.E2] = make("integer", "1")
   else
      local signed = value < 0 or (value == 0 and 1 / value == -math.huge)
      local is_integer = native_integer or
      not host_min_integer and value % 1 == 0 and math.abs(value) <= 9007199254740992 and not (value == 0 and signed)
      local magnitude = signed and -value or value
      if is_integer then
         number = make("integer", string.format("%d", magnitude))
      else
         local text = string.format("%.17g", magnitude)
         if not text:find("[%.eE]") then text = text .. ".0" end
         number = make("number", text)
      end
      if signed then
         paren = make("paren", "(")
         local negated = make("op_unm", "-")
         negated[BLOCK_INDEXES.OP.E1] = number
         number = negated
      end
   end
   if paren then
      paren[BLOCK_INDEXES.PAREN.EXP] = number
      return paren
   end
   return number
end

local function literal_key_less(a, b)
   local key_type = type(a)
   if key_type ~= type(b) then return key_type < type(b) end
   if type(a) == "number" then return a < (b) end
   if type(a) == "string" then return a < (b) end
   return a == false and b == true
end

local function value_to_block(value, make, seen)
   if type(value) == "string" then
      return make("string", (string.format("%q", value):gsub("\\\n", "\\n")))
   elseif type(value) == "number" then
      return number_block(value, make)
   elseif type(value) == "boolean" then
      return make("boolean", value and "true" or "false")
   elseif value == nil then
      return make("nil", "nil")
   elseif type(value) == "table" then
      assert(not seen[value], "to_block cannot convert a cyclic table")
      seen[value] = true
      local result = make("literal_table", "{")
      local keys = {}
      for key in next, value do keys[#keys + 1] = key end
      table.sort(keys, literal_key_less)
      local indexes = BLOCK_INDEXES.LITERAL_TABLE_ITEM
      for _, key in ipairs(keys) do
         local item = make("literal_table_item", "[")
         item[indexes.KEY] = value_to_block(key, make, seen)
         item[indexes.VALUE] = value_to_block(rawget(value, key), make, seen)
         result[#result + 1] = item
      end
      seen[value] = nil
      return result
   end
   error("to_block cannot convert a value of type " .. type(value), 0)
end

function macro_eval.new_env(errs)
   local env = {
      macros = {
         asm = function(body)
            return require("teal.inline_asm").expand(body)
         end,
         code = function(b)
            return b:as_table_block()
         end,
      },
      signatures = {
         code = { kinds = { "either" }, vararg = "" },
         asm = { kinds = { "expr" }, vararg = "" },
      },
      imported_aliases = {},
      visited = {},
      keep_positions = nil,
      where = { f = "@macro", y = 1, x = 1 },
      warnings = {},
      sandbox = {
         block = function(_)
            return { kind = "statements", f = "@macro", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
         end,
         expect = function(_, _)
            error("macro env not initialized")
            return nil
         end,
         clone = function(v, splice_name)
            return clone_value(v, splice_name)
         end,

         BLOCK_INDEXES = BLOCK_INDEXES,

         math = math,
         string = string,
         table = table,
         pairs = pairs,
         ipairs = ipairs,
         tostring = tostring,
         tonumber = tonumber,
         type = type,
         error = error,
         pcall = pcall,
         unpack = (_G).unpack,
         select = select,
         coroutine = coroutine,
         assert = assert,

         next = next,
         xpcall = xpcall,
         print = print,
         _VERSION = _VERSION,

         getmetatable = getmetatable,
         setmetatable = setmetatable,

         rawget = rawget,
         rawset = rawset,
         rawequal = rawequal,
         rawlen = rawlen,

         utf8 = utf8,
         bit = (_G).bit,

         os = {
            clock = os.clock,
            date = os.date,
            difftime = os.difftime,
            time = os.time,
         },









      },
   }
   env.sandbox.warn = function(message)
      assert(type(message) == "string", "warn expects a string")
      local warning = errors.at(env.where, message)
      warning.tag = "macro"
      table.insert(env.warnings, warning)
   end
   local function make_block(kind, tk)
      local w = env.where
      local b = { kind = kind, f = w.f, y = w.y, x = w.x, tk = tk, yend = w.y, xend = w.x }
      return setmetatable(b, block.metatable)
   end
   env.sandbox.block = function(kind)
      if not block.BLOCK_KINDS[kind] then
         local w = env.where
         table.insert(errs, { filename = w.f, y = w.y, x = w.x, msg = "unknown block kind: " .. tostring(kind) })
      end
      return make_block(kind, "")
   end
   env.sandbox.to_block = function(value)
      return value_to_block(value, make_block, {})
   end
   env.sandbox.__teal_block = function(b, source)
      remember_blocks(b, {})
      if source then block.set_source_text(b, source) end
      return b
   end
   env.sandbox.expect = function(b, k)
      if b and b.kind == k then
         return b
      end
      table.insert(errs, { filename = env.where.f, y = env.where.y, x = env.where.x, msg = "expected " .. k .. ", got " .. (b and b.kind or "nil") })
      return nil
   end

   env.sandbox.clone = function(v, splice_name)
      return clone_value(v, splice_name, env.keep_positions)
   end
   return env
end

local function is_expression_kind(k)
   return k == "nil" or k == "string" or k == "number" or k == "integer" or
   k == "boolean" or k == "literal_table" or k == "function" or
   k == "identifier" or k == "..." or k == "paren" or k == "conditional" or k == "macro_invocation" or k == "typeof_expression" or
   k:sub(1, 3) == "op_"
end



local function validate_statement_positions(b, statement)
   if statement then

      while b.kind == "paren" and b[BLOCK_INDEXES.PAREN.EXP] do
         b = b[BLOCK_INDEXES.PAREN.EXP]
      end
      if not block.is_statement(b.kind) then
         return nil
      end
   end
   if b.kind ~= "macro_quote" and not block.is_macro_declaration(b.kind) then
      for i = 1, child_limit(b) do
         local child = b[i]
         if child then
            local checked = validate_statement_positions(child, b.kind == "statements")
            if not checked then
               return nil
            end
            b[i] = checked
         end
      end
   end
   return b
end


local function add_for_shadows(b)
   if b.kind == "forin" or b.kind == "fornum" then
      local map = BLOCK_INDEXES[b.kind:upper()]
      local body = b[map.BODY]

      local var = b[1]
      if b.kind == "forin" then
         var = var and var[1]
      end

      if body and var and var.kind == "identifier" then
         local name = var.tk

         local function at(kind)
            return { kind = kind, tk = name, f = b.f, y = b.y, x = b.x, yend = b.y, xend = b.x }
         end

         local LD = BLOCK_INDEXES.LOCAL_DECLARATION
         local stmt = at("local_declaration")
         stmt[LD.VARS] = at("variable_list")
         stmt[LD.VARS][1] = at("identifier")
         stmt[LD.EXPS] = at("expression_list")
         stmt[LD.EXPS][1] = at("identifier")

         table.insert(body, 1, stmt)
      end
   end

   for idx = 1, child_limit(b) do
      local child = b[idx]
      if child then add_for_shadows(child) end
   end
end

local function compile_macro(mb, filename, read_lang, env, errs)
   local name_block = mb[BLOCK_INDEXES.LOCAL_MACRO.NAME]
   if not name_block or name_block.kind ~= "identifier" then
      return
   end
   local name = name_block.tk
   local owner_key = path_block_to_string(mb[BLOCK_INDEXES.LOCAL_MACRO.OWNER])
   local macro_key = owner_key and (owner_key .. "." .. name) or name
   local import_alias = mb[BLOCK_INDEXES.LOCAL_MACRO.IMPORT_ALIAS]
   if import_alias and import_alias.kind == "identifier" then
      env.imported_aliases[import_alias.tk] = true
   end

   local sig = { kinds = {}, vararg = "" }
   local args = mb[BLOCK_INDEXES.LOCAL_MACRO.ARGS]
   if args then
      local idx = 1
      for _, ab in ipairs(args) do
         local annot = ab[BLOCK_INDEXES.ARGUMENT.TYPE]
         local expected = block.macro_parameter_kind(annot)
         if not annot then
            table.insert(errs, { filename = filename, y = ab.y, x = ab.x, msg = "macro '" .. macro_key .. "' argument missing type; expected 'Statement', 'Expression', or 'Statement | Expression'" })
         elseif not expected then
            table.insert(errs, { filename = filename, y = annot.y, x = annot.x, msg = "macro '" .. macro_key .. "' argument type must be 'Statement', 'Expression', or 'Statement | Expression'" })
         end
         if ab.tk == "..." then
            sig.vararg = expected or "expr"
         else
            sig.kinds[idx] = expected or "expr"
            idx = idx + 1
         end
      end
   end

   if mb[BLOCK_INDEXES.LOCAL_MACRO.INTERPOLATION] then
      env.macros[macro_key] = require("teal.interpolation").expand
      env.signatures[macro_key] = sig
      return
   end

   local cache_key = filename .. "\0" .. read_lang .. "\0" .. macro_key .. "\0" ..
   tostring(mb.y) .. ":" .. tostring(mb.x)
   local cached = compiled_macros[cache_key]
   local chunk
   local load_err
   if cached and same_macro_syntax(mb, cached.syntax) then
      chunk, load_err = load(cached.bytecode, name, "b", env.sandbox)
   else
      local snapshot, snapshot_size = snapshot_macro(mb)
      local lua_generator = require("teal.gen.lua_generator")
      local single = { kind = "statements", y = mb.y, x = mb.x, tk = mb.tk, yend = mb.yend, xend = mb.xend }
      single[1] = mb

      add_for_shadows(single)

      local mast, perrs = ast.parse_macro(single, filename, read_lang)
      if #perrs > 0 then
         for _, e in ipairs(perrs) do table.insert(errs, e) end
         return
      end

      local host_name = name
      if name:sub(1, 1) == "(" then
         host_name = "__teal_operator_macro";
         (mast)[1].name.tk = host_name
      end
      local code = lua_generator.generate(mast, macro_gen_target, lua_generator.fast_opts)
      chunk, load_err = load(code .. "\nreturn " .. host_name, name, "t", env.sandbox)
      if chunk then
         cache_compiled_macro(cache_key, snapshot, string.dump(chunk), snapshot_size)
      end
   end
   if not chunk then
      table.insert(errs, { filename = filename, y = mb.y, x = mb.x, msg = load_err })
      return
   end
   local ok, fn_raw = pcall(chunk)
   if not ok then
      table.insert(errs, { filename = filename, y = mb.y, x = mb.x, msg = tostring(fn_raw) })
      return
   end
   local operator = mb[BLOCK_INDEXES.LOCAL_MACRO.OPERATOR]
   local binding = operator and operator[BLOCK_INDEXES.OPERATOR_SPEC.BINDING].tk
   if type(fn_raw) == "function" then
      env.macros[macro_key] = fn_raw
      if binding then env.macros[binding] = fn_raw end
   else
      table.insert(errs, { filename = filename, y = mb.y, x = mb.x, msg = "macro '" .. macro_key .. "' did not compile to a function" })
      return
   end
   env.signatures[macro_key] = sig
   if binding then env.signatures[binding] = sig end
end

local function compile_macro_alias(mb, env)
   local name_block = mb[BLOCK_INDEXES.LOCAL_MACRO.NAME]
   local target_key = path_block_to_string(mb[BLOCK_INDEXES.LOCAL_MACRO.TARGET])
   if not name_block or name_block.kind ~= "identifier" or not target_key then
      return true
   end

   local target = env.macros[target_key]
   if not target then
      return false
   end

   env.macros[name_block.tk] = target
   env.signatures[name_block.tk] = env.signatures[target_key]
   local operator = mb[BLOCK_INDEXES.LOCAL_MACRO.OPERATOR]
   if operator then
      local binding = operator[BLOCK_INDEXES.OPERATOR_SPEC.BINDING].tk
      env.macros[binding] = target
      env.signatures[binding] = env.signatures[target_key]
   end
   return true
end

local function compile_macro_aliases(aliases, env)
   local pending = aliases

   while #pending > 0 do
      local unresolved = {}
      local resolved_any = false

      for _, alias in ipairs(pending) do
         if compile_macro_alias(alias, env) then
            resolved_any = true
         else
            table.insert(unresolved, alias)
         end
      end

      if #unresolved == 0 or not resolved_any then
         return
      end

      pending = unresolved
   end
end

local traverse_invoking_macros
local eval_macro_invocation

eval_macro_invocation = function(b, filename, env, errs, context)
   local mexp = b
   local mname_block = mexp[BLOCK_INDEXES.MACRO_INVOCATION.MACRO]
   local mname
   local has_colon
   mname, has_colon = macro_target_key(mname_block)
   if has_colon then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = "method-style macro invocation is not supported; use owner.macro!()" })
      return b
   end
   if not mname then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = "invalid macro invocation target" })
      return b
   end
   local public_name = mname:match("^@operator:.*:([^:]+)$") or mname
   local operator_use = b[BLOCK_INDEXES.MACRO_INVOCATION.OPERATOR]
   local display_name = operator_use and ("operator '" .. b.tk .. "'") or ("macro '" .. public_name .. "'")
   local fn = env.macros[mname]
   if not fn then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = "unknown " .. display_name })
      return b
   end
   local argv = {}
   local sig = env.signatures[mname]
   local args = mexp[BLOCK_INDEXES.MACRO_INVOCATION.ARGS]

   if sig then
      local provided = args and #args or 0
      local required = #sig.kinds
      local has_vararg = sig.vararg ~= ""
      if provided < required or ((not has_vararg) and provided > required) then
         table.insert(errs, {
            filename = filename,
            y = mname_block.y,
            x = mname_block.x,
            msg = display_name .. " expects " .. tostring(required) .. (required == 1 and " argument" or " arguments") .. ", got " .. tostring(provided),
         })
         return b
      end
   end
   local argument_errors = #errs
   if args then
      for i, ab in ipairs(args) do
         if ab.kind == "macro_quote" and ab[BLOCK_INDEXES.MACRO_QUOTE.BLOCK] then
            ab = ab[BLOCK_INDEXES.MACRO_QUOTE.BLOCK]
         end
         local expected
         if sig then
            expected = sig.kinds and sig.kinds[i] or (sig.vararg ~= "" and sig.vararg or nil)
         end
         if expected == "either" then
            expected = ab.kind == "statements" and "stmt" or "expr"
         end
         if expected == "stmt" then
            if not ab or ab.kind ~= "statements" then
               table.insert(errs, { filename = filename, y = ab and ab.y or b.y, x = ab and ab.x or b.x, msg = display_name .. " argument " .. tostring(i) .. " must be a Statement" })
            end
         elseif expected == "expr" then
            if ab and ab.kind == "statements" then
               if #ab == 1 and is_expression_kind(ab[1].kind) then
                  ab = ab[1]
               else
                  table.insert(errs, { filename = filename, y = ab.y, x = ab.x, msg = display_name .. " argument " .. tostring(i) .. " must be an Expression" })
               end
            end
         end
         if ab then
            local argument_context = expected == "stmt" and "stmt" or "expr"
            table.insert(argv, traverse_invoking_macros(ab, filename, env, errs, argument_context))
         end
      end
   end
   if #errs > argument_errors then
      return b
   end


   local keep_positions = {}
   for _, ab in ipairs(argv) do remember_blocks(ab, keep_positions) end
   local prev_where = env.where
   local prev_keep = env.keep_positions
   local current_where = { f = filename, y = mname_block.y, x = mname_block.x }
   env.where = current_where
   env.keep_positions = keep_positions
   local ok
   local res
   if #argv <= 64 then
      ok, res = protected_call(fn, _tl_table_unpack(argv, 1, #argv))
   else


      ok, res = protected_call(function()
         return fn(_tl_table_unpack(argv, 1, #argv))
      end)
   end
   env.where = prev_where
   env.keep_positions = prev_keep
   if not ok then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = tostring(res) })
      return b
   end
   if type(res) ~= "table" or not res.kind then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = display_name .. " did not return a Block" })
      return b
   end
   local wy = current_where.y
   local wx = current_where.x
   reanchor_block_positions(res, wy, wx, {}, keep_positions)
   if prev_keep then
      propagate_kept(res, keep_positions, prev_keep, {})
   end
   if context == "expr" and res.kind == "statements" then
      if #res == 1 and is_expression_kind(res[1].kind) then
         res = res[1]
      else
         table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = display_name .. " returned statements in an expression context; invoke it as a standalone statement" })
         return b
      end
   end

   local previous_errors = #errs
   local expanded = traverse_invoking_macros(res, filename, env, errs, context)
   if #errs > previous_errors then
      return b
   end
   if context == "expr" and not is_expression_kind(expanded.kind) then
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = display_name .. " returned statements in an expression context; invoke it as a standalone statement" })
      return b
   end
   local checked = validate_statement_positions(expanded, context == "stmt")
   if not checked then
      local message = operator_use and "operator expression cannot be used as a statement" or
      (display_name .. " returned an expression that cannot be used as a statement; assign or return its value")
      table.insert(errs, { filename = filename, y = b.y, x = b.x, msg = message })
      return b
   end
   if operator_use and context == "expr" then
      checked = {
         kind = "paren", tk = "(", f = filename, y = b.y, x = b.x,
         [BLOCK_INDEXES.PAREN.EXP] = checked,
         [BLOCK_INDEXES.PAREN.OPERATOR_GROUPING] = { kind = "operator_grouping", tk = "", f = filename, y = b.y, x = b.x },
      }
   end
   if env.expansions then
      local site = mname_block
      while site.kind == "op_dot" do site = site[BLOCK_INDEXES.OP.E2] end
      local line = env.expansions[site.y] or {}
      line[site.x] = checked
      env.expansions[site.y] = line
   end
   return checked
end

local function expand_assignment_target(target, filename, env, errs)
   local previous_errors = #errs
   local expanded = traverse_invoking_macros(target, filename, env, errs, "expr")
   if #errs > previous_errors then
      return expanded
   end


   while expanded.kind == "paren" and expanded[BLOCK_INDEXES.PAREN.OPERATOR_GROUPING] do
      expanded = expanded[BLOCK_INDEXES.PAREN.EXP]
   end
   if expanded.kind ~= "identifier" and expanded.kind ~= "op_index" and expanded.kind ~= "op_dot" then
      table.insert(errs, { filename = filename, y = target.y, x = target.x, msg = "invalid assignment target: expected a variable, field, or index" })
      return target
   end
   return expanded
end

traverse_invoking_macros = function(b, filename, env, errs, context)


   local seen = env.visited
   if seen[b] then return b end
   seen[b] = true
   if b.kind == "macro_invocation" then
      return eval_macro_invocation(b, filename, env, errs, context)
   end

   local patches
   local kind = b.kind
   for i = 1, child_limit(b) do
      local child = b[i]
      if child then
         local ret
         if kind == "assignment" and i == BLOCK_INDEXES.ASSIGNMENT.VARS then
            for j, target in ipairs(child) do
               child[j] = expand_assignment_target(target, filename, env, errs)
            end
         elseif child.kind == "macro_invocation" then
            ret = eval_macro_invocation(child, filename, env, errs, kind == "statements" and "stmt" or "expr")
            if ret.kind == "statements" then
               patches = patches or {}
               patches[i] = ret
            else
               b[i] = ret
            end
         else
            traverse_invoking_macros(child, filename, env, errs, context)
         end
      end
   end

   if patches then


      local expanded = {}
      local at = 0
      local count = #b
      for i = 1, count do
         local patch = patches[i]
         if patch then
            for j = 1, #patch do
               at = at + 1
               expanded[at] = patch[j]
            end
         else
            at = at + 1
            expanded[at] = b[i]
         end
      end
      for i = 1, at do b[i] = expanded[i] end
      for i = at + 1, count do b[i] = nil end
   end

   return b
end

local function local_require_alias(stmt)
   if not stmt or stmt.kind ~= "local_declaration" then
      return nil
   end
   local vars = stmt[BLOCK_INDEXES.LOCAL_DECLARATION.VARS]
   local exps = stmt[BLOCK_INDEXES.LOCAL_DECLARATION.EXPS]
   if not vars or not exps or #vars ~= 1 or #exps ~= 1 then
      return nil
   end
   local v = vars[1]
   if not v or v.kind ~= "identifier" then
      return nil
   end
   local module_name = require_call_module_name(exps[1])
   if not module_name then
      return nil
   end
   return v.tk
end





local function collect_alias_uses(b, owner, aliases,
   uses, counts, visited)
   if visited[b] == owner then return end
   visited[b] = owner
   local kind = b.kind
   if kind == "identifier" and aliases[b.tk] then
      local own = uses[owner]
      if not own then
         own = {}
         uses[owner] = own
      end
      if not own[b.tk] then
         own[b.tk] = true
         counts[b.tk] = (counts[b.tk] or 0) + 1
      end
   end
   local member = kind == "op_dot" or kind == "op_colon"
   for i = 1, child_limit(b) do
      local child = b[i]
      if child and not (member and i == BLOCK_INDEXES.OP.E2) then
         collect_alias_uses(child, owner, aliases, uses, counts, visited)
      end
   end
end

local function remove_macro_only_requires(node, imported_aliases)
   if not next(imported_aliases) then return end
   local uses = {}
   local counts = {}
   local visited = {}
   local occurrences = {}
   local count = #node
   for i = 1, count do
      local stmt = node[i]
      occurrences[stmt] = (occurrences[stmt] or 0) + 1
      collect_alias_uses(stmt, stmt, imported_aliases, uses, counts, visited)
   end
   local removed = {}
   for i = count, 1, -1 do
      local stmt = node[i]
      local alias = local_require_alias(stmt)
      local own = uses[stmt]
      if alias and imported_aliases[alias] and (counts[alias] or 0) == (own and own[alias] and 1 or 0) then
         removed[i] = true
         occurrences[stmt] = occurrences[stmt] - 1
         if occurrences[stmt] == 0 and own then
            for name in pairs(own) do counts[name] = counts[name] - 1 end
         end
      end
   end
   local at = 0
   for i = 1, count do
      if not removed[i] then
         at = at + 1
         node[at] = node[i]
      end
   end
   for i = at + 1, count do node[i] = nil end
end

function macro_eval.compile_all_and_expand(node, filename, read_lang, errs, expansions)
   local env = macro_eval.new_env(errs)
   env.expansions = expansions
   local aliases = {}

   local collected_operators = {}
   local function collect_operators(b)
      if collected_operators[b] then return end
      collected_operators[b] = true
      if block.is_macro_declaration(b.kind) or b.kind == "macro_quote" then return end
      local remove
      for index = 1, child_limit(b) do
         local child = b[index]
         if child then
            if block.is_macro_declaration(child.kind) and child[BLOCK_INDEXES.LOCAL_MACRO.OPERATOR] then
               if child[BLOCK_INDEXES.LOCAL_MACRO.TARGET] then aliases[#aliases + 1] = child
               else compile_macro(child, child.f or filename, read_lang, env, errs) end
               remove = remove or {}
               remove[index] = true
            else
               collect_operators(child)
            end
         end
      end
      if remove then
         local at = 0
         local count = #b
         for index = 1, count do
            if not remove[index] then
               at = at + 1
               b[at] = b[index]
            end
         end
         for index = at + 1, count do b[index] = nil end
      end
   end
   collect_operators(node)

   local at = 0
   local count = #node
   for i = 1, count do
      local it = node[i]
      if it and block.is_macro_declaration(it.kind) then
         if it[BLOCK_INDEXES.LOCAL_MACRO.TARGET] then
            aliases[#aliases + 1] = it
         else
            compile_macro(it, it.f or filename, read_lang, env, errs)
         end
      else
         at = at + 1
         node[at] = it
      end
   end
   for i = at + 1, count do node[i] = nil end

   compile_macro_aliases(aliases, env)

   node = traverse_invoking_macros(node, filename, env, errs, "stmt")
   remove_macro_only_requires(node, env.imported_aliases)
   return node, #env.warnings > 0 and env.warnings or nil
end

return macro_eval
