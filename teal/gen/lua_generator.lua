local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local assert = _tl_compat and _tl_compat.assert or assert; local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local string = _tl_compat and _tl_compat.string or string; local table = _tl_compat and _tl_compat.table or table; local _tl_table_unpack = unpack or table.unpack; local type = type; local utf8 = _tl_compat and _tl_compat.utf8 or utf8






local targets = require("teal.gen.targets")
local metamethods = require("teal.metamethods")


local types = require("teal.types")












local traversal = require("teal.traversal")



local lua_generator = { Options = {} }












local tight_op = {
   [1] = {
      ["-"] = true,
      ["~"] = true,
      ["#"] = true,
   },
   [2] = {
      ["."] = true,
      [":"] = true,
   },
}

local spaced_op = {
   [1] = {
      ["not"] = true,
   },
   [2] = {
      ["or"] = true,
      ["and"] = true,
      ["<"] = true,
      [">"] = true,
      ["<="] = true,
      [">="] = true,
      ["~="] = true,
      ["=="] = true,
      ["|"] = true,
      ["~"] = true,
      ["&"] = true,
      ["<<"] = true,
      [">>"] = true,
      ["~>>"] = true,
      ["??"] = true,
      [".."] = true,
      ["+"] = true,
      ["-"] = true,
      ["*"] = true,
      ["/"] = true,
      ["//"] = true,
      ["%"] = true,
      ["^"] = true,
   },
}


local bit_names = {
   ["&"] = "band", ["|"] = "bor", ["~"] = "bxor",
   [">>"] = "rshift", ["<<"] = "lshift", ["~>>"] = "arshift",
}



local bit_impl = {
   bnot = "function(a) return -1 - signed(uint(a)) end",
   band = "function(a, b) return signed(intersect(uint(a), uint(b))) end",
   bor = "function(a, b) a, b = uint(a), uint(b); return signed(a + b - intersect(a, b)) end",
   bxor = "function(a, b) a, b = uint(a), uint(b); return signed(a + b - 2 * intersect(a, b)) end",
   lshift = "function(a, b) local n = uint(b) % 32; return signed((uint(a) % (2 ^ (32 - n))) * 2 ^ n) end",
   rshift = "function(a, b) return signed(floor(uint(a) / 2 ^ (uint(b) % 32))) end",
   arshift = "function(a, b) return floor(signed(uint(a)) / 2 ^ (uint(b) % 32)) end",
}

local function bit_factory(used)
   local parts = { "(function() local floor = math.floor; " }


   table.insert(parts, [[local function uint(x)
      local v = x + 6755399441055744.0;
      if v >= 4503599627370496 and v < 9007199254740992 then return v % 4294967296 end;
      if v < 0 then v = -v end;
      if v == 0 or v ~= v or v == math.huge then return 0 end;
      while v >= 9007199254740992 do v = v * 0.5 end;
      while v < 4503599627370496 do v = v * 2 end;
      return v % 4294967296 end; ]])
   table.insert(parts, "local function signed(x) if x >= 2147483648 then return x - 4294967296 end; return x end; ")
   if used.band or used.bor or used.bxor then
      table.insert(parts, [[local intersect = bit32 and bit32.band or function(a, b)
         local value, place = 0, 1;
         while a > 0 and b > 0 do
            local x, y = a % 2, b % 2; value = value + place * x * y;
            a, b, place = (a - x) / 2, (b - y) / 2, place * 2 end;
         return value end; ]])
   end
   table.insert(parts, "return {")
   for _, name in ipairs({ "bnot", "band", "bor", "bxor", "lshift", "rshift", "arshift" }) do
      if used[name] then
         table.insert(parts, name .. " = bit and bit." .. name .. " or " .. bit_impl[name] .. ", ")
      end
   end
   if used.meta then
      table.insert(parts, "meta = function(m, side, a, b) local v = a; if side == 2 then v = b end; return (getmetatable(v)[m](a, b)) end, ")
   end
   table.insert(parts, "} end)()")
   return (table.concat(parts):gsub("\n *", " "))
end

lua_generator.default_opts = {
   preserve_indent = true,
   preserve_newlines = true,
   preserve_hashbang = false,
}

lua_generator.fast_opts = {
   preserve_indent = false,
   preserve_newlines = true,
   preserve_hashbang = false,
}

function lua_generator.generate(ast, gen_target, opts)
   local indent = 0

   opts = opts or lua_generator.default_opts







   local function increment_indent(_, node)
      local child = node.body or node[1]
      if not child then
         return
      end
      if not indent then
         indent = 1
      else
         indent = indent + 1
      end
   end

   local function decrement_indent()
      if not indent then
         indent = 0
      else
         indent = indent - 1
      end
   end

   if not opts.preserve_indent then
      increment_indent = nil
      decrement_indent = function() end
   end

   local function add_string(out, s)
      table.insert(out, s)
      if string.find(s, "\n", 1, true) then
         for _nl in s:gmatch("\n") do
            out.h = out.h + 1
         end
      end
   end

   local function add_child(out, child, space, current_indent)
      if #child == 0 then
         return
      end

      if child.y ~= -1 and child.y < out.y then
         out.y = child.y
      end

      if child.y > out.y + out.h and opts.preserve_newlines then
         local delta = child.y - (out.y + out.h)
         out.h = out.h + delta
         table.insert(out, ("\n"):rep(delta))
      else
         if space then
            if space ~= "" then
               table.insert(out, space)
            end
            current_indent = nil
         end
      end
      if current_indent and opts.preserve_indent then
         table.insert(out, ("   "):rep(current_indent))
      end
      table.insert(out, child)
      out.h = out.h + child.h
   end

   local function append_output(out, parts)
      for i = 1, #out do
         local s = out[i]
         if type(s) == "table" then
            append_output(s, parts)
         else
            parts[#parts + 1] = s
         end
      end
   end

   local function first_output_character(out)
      for _, part in ipairs(out) do
         local first
         if type(part) == "table" then
            first = first_output_character(part)
         else
            first = part:match("^%s*(.)")
         end
         if first then
            return first
         end
      end
   end

   local function print_record_def(typ)
      local out = { "{" }
      local i = 0
      for fname, ftype in traversal.fields_of(typ) do
         if ftype.typename == "typedecl" then
            local def = ftype.def
            if def.typename == "generic" then
               def = def.t
            end
            if def.typename == "record" then
               if i > 0 then
                  table.insert(out, ",")
               end
               i = i + 1
               table.insert(out, " ")
               table.insert(out, fname)
               table.insert(out, " = ")
               table.insert(out, print_record_def(def))
            end
         end
      end
      if i > 0 then
         table.insert(out, " ")
      end
      table.insert(out, "}")
      return table.concat(out)
   end

   local visit_node = { skip_typeof_operands = true }
   local typeof_outputs

   local lua_54_attribute = {
      ["const"] = " <const>",
      ["close"] = " <close>",
      ["total"] = " <const>",
   }

   local function emit_exactly(_, node, _children)
      local out = { y = node.y, h = 0 }
      add_string(out, node.tk)
      return out
   end

   local emit_exactly_visitor_cbs = { after = emit_exactly }

   local emit_nothing_visitor_cbs = {
      after = function(_, node, _children)
         local out = { y = node.y, h = 0 }
         return out
      end,
   }

   local gen_error
   local function emit_number(_, node)
      local literal, err = targets.number_literal(node.tk, gen_target)
      if err and not gen_error then
         gen_error = ("%s:%d:%d: %s"):format(node.f or "<input>", node.y, node.x, err)
      end
      return { y = node.y, h = 0, literal or "nil" }
   end

   local function starts_with_longstring(n)
      while n.e1 do n = n.e1 end
      return n.is_longstring
   end

   local tmp_id = 0
   local reserved
   local frame_locals = {}
   local function collect_bindings()
      if reserved then return end
      reserved = {}







      local scope = { names = {} }
      local stack = {}
      local parameters = {}
      local function_bodies = {}
      local function enter(inherit)
         table.insert(stack, scope)
         scope = { names = {}, parent = inherit and scope or nil }
      end
      local function leave()
         scope = table.remove(stack)
         return nil
      end
      local function reserve(_, n)
         if n.tk then reserved[n.tk] = true end
         if n.label then reserved[n.label] = true end
         if n.name then reserved[n.name.tk] = true end
      end
      local function func(_, n)
         if n.kind == "local_function" then scope.names[n.name.tk] = true end
         parameters[n.body] = n.args
         function_bodies[n.body] = true
      end
      local names = {
         skip_typeof_operands = true,
         cbs = {
            variable = { before = function(_, n)
               reserve(nil, n)
               local enclosing = scope
               while enclosing do
                  if enclosing.names[n.tk] then frame_locals[n] = n.tk; break end
                  enclosing = enclosing.parent
               end
            end, },
            identifier = { before = reserve }, argument = { before = reserve },
            label = { before = reserve }, ["goto"] = { before = reserve },
            ["function"] = { before = func }, local_function = { before = func },
            global_function = { before = func }, record_function = { before = func },
            forin = { before = function(_, n) parameters[n.body] = n.vars end },
            fornum = { before = function(_, n) parameters[n.body] = { n.var } end },
            ["repeat"] = { before = function() enter(true) end, after = leave },
            statements = {
               before = function(_, n)
                  if not n.is_repeat then enter(not function_bodies[n]) end
                  if parameters[n] then
                     for _, v in ipairs(parameters[n]) do scope.names[v.name and v.name.tk or v.tk] = true end
                  end
               end,
               after = function(_, n)
                  if not n.is_repeat then leave() end
               end,
            },
            local_declaration = { after = function(_, n)
               for _, v in ipairs(n.vars) do scope.names[v.tk] = true end
            end, },
            local_type = { after = function(_, n)
               if not n.var.elide_type then scope.names[n.var.tk] = true end
            end, },
         },
      }
      traversal.traverse_nodes(nil, ast, names, {})
   end

   local function frame_local(n)
      if not n then return nil end
      while n.kind == "paren" or (n.op and n.op.op == "as") do n = n.e1 end
      if n.kind == "variable" then
         collect_bindings()
         return frame_locals[n]
      end
   end

   local function next_tmp(prefix)
      collect_bindings()
      local name
      repeat
         tmp_id = tmp_id + 1
         name = prefix .. tostring(tmp_id)
      until not reserved[name]
      return name
   end






































   local method_recvs = {}
   local opt_chains = {}
   local lhs_parts_map = {}
   local loop_stack = {}
   local loop_bodies = {}
   local chain_continues = {}

   local function contains_varargs(n)
      if not n then return false end
      local k = n.kind
      if k == "..." then return true end
      if k == "function" or k == "local_function" or k == "global_function" or k == "record_function" or k == "typeof_expression" then
         return false
      end
      if contains_varargs(n.e1) or contains_varargs(n.e2) or contains_varargs(n.e3) or contains_varargs(n.exp) then
         return true
      end
      if contains_varargs(n.key) or contains_varargs(n.value) then return true end
      if n.vars and contains_varargs(n.vars) then return true end
      if n.exps and contains_varargs(n.exps) then return true end
      for i = 1, #n do
         if contains_varargs(n[i]) then return true end
      end
      return false
   end








   local vararg_scopes = { {} }
   local vararg_helper
   local vararg_factory = "(function() local unpack, select = unpack or table.unpack, select; return function(...) local t, n = {...}, select('#', ...); return function() return unpack(t, 1, n) end end end)()"

   local function forward_varargs(has_va)
      if has_va and gen_target == "5.1" then
         collect_bindings()
         if reserved.arg then
            local scope = vararg_scopes[#vararg_scopes]
            scope.getter = scope.getter or next_tmp("_tl_args")
            vararg_helper = vararg_helper or next_tmp("_tl_varargs")
            return false
         end
      end
      return has_va
   end

   local function finish_varargs(scope)
      if scope.getter then
         for _, use in ipairs(scope.uses) do use[1] = scope.getter .. "()" end
      end
   end

   local bitlib
   local used_bits = {}
   local function emit_bit(y, op, lhs, rhs, meta, lhs_node, rhs_node)
      bitlib = bitlib or next_tmp("_tl_bit")
      local name = rhs and bit_names[op] or "bnot"
      local out = { y = y, h = 0 }
      local deferred
      if rhs_node and frame_local(lhs_node) and rhs_node.kind ~= "integer" and rhs_node.kind ~= "number" and not frame_local(rhs_node) then


         local right = next_tmp("_tl_rhs")
         deferred = rhs
         rhs = { y = y, h = 0, right }
         table.insert(out, "(function(" .. right .. ") return ")
      end
      if meta then
         used_bits.meta = true
         local metamethod = rhs and metamethods.binop_to_metamethod[op] or metamethods.unop_to_metamethod[op]
         table.insert(out, bitlib .. ".meta(" .. string.format("%q", metamethod) .. ", " .. tostring(meta) .. ", ")
      else
         used_bits[name] = true
         table.insert(out, bitlib .. "." .. name .. "(")
      end
      add_child(out, lhs)
      if rhs then
         table.insert(out, ", (")
         add_child(out, rhs)
         table.insert(out, ")")
      end
      table.insert(out, ")")
      if deferred then
         table.insert(out, " end)(")
         add_child(out, deferred)
         table.insert(out, ")")
      end
      return out
   end

   local function emit_binop_out(y, op_str, lhs_out, rhs_out, meta, lhs, rhs)
      if op_str == "~>>" or (gen_target == "5.1" and bit_names[op_str]) then
         return emit_bit(y, op_str, lhs_out, rhs_out, meta, lhs, rhs)
      end
      local out = { y = y, h = 0 }
      table.insert(out, "((")
      add_child(out, lhs_out)
      table.insert(out, ") " .. op_str .. " (")
      add_child(out, rhs_out)
      table.insert(out, "))")
      return out
   end

   local function local_value(out, expr, name)
      local tmp = next_tmp(name)
      table.insert(out, "local " .. tmp .. " = ")
      add_child(out, expr)
      table.insert(out, "; ")
      return tmp
   end

   local function write_target(out, node, target, rhs)
      local value = node.compound and emit_binop_out(node.y, node.compound, target, rhs, node.exps[1].op.meta_on_operand) or rhs
      local tmp = local_value(out, value, "_tl_value")
      add_child(out, target)
      table.insert(out, " = " .. tmp)
   end




   local function emit_chain(ch, assignment, rhs)
      local out = { y = ch.y, h = 0 }
      local cur = next_tmp("_tl_o")
      local has_va = not assignment and forward_varargs(ch.has_va)
      if assignment then
         table.insert(out, "repeat local " .. cur .. " = ")
         add_child(out, ch.base)
         table.insert(out, "; ")
      else
         table.insert(out, "(function(" .. cur .. (has_va and ", ...) " or ") "))
      end
      local function guard(name)
         table.insert(out, "if " .. name .. " == nil then " .. (assignment and "break" or "return nil") .. " end; ")
      end
      local method
      for i, st in ipairs(ch.steps) do
         if st.safe then guard(cur) end
         local receiver = i == 1 and frame_local(ch.base_node)
         local expr = { y = ch.y, h = 0, cur }
         if st.kind == "method_call" then
            if st.safe_call then
               local declaration = method and "" or "local "
               method = method or next_tmp("_tl_m")
               table.insert(out, declaration .. method .. " = " .. cur .. ".")
               add_child(out, st.name)
               table.insert(out, "; ")
               guard(method)
               expr[1] = method .. "(" .. cur
               if #st.args > 0 then table.insert(expr, ", ") end
            else
               table.insert(expr, ":")
               add_child(expr, st.name)
               table.insert(expr, "(")
            end
            add_child(expr, st.args)
            table.insert(expr, ")")
         elseif st.kind == "call" then
            table.insert(expr, "(")
            add_child(expr, st.args)
            table.insert(expr, ")")
         elseif st.kind == "index" then
            if receiver or (assignment and i == #ch.steps) then
               local key = frame_local(st.key_node) or local_value(out, st.key, "_tl_k")
               expr[1] = (receiver or cur) .. "[" .. key .. "]"
            else
               table.insert(expr, "[ ")
               add_child(expr, st.key)
               table.insert(expr, " ]")
            end
         else
            expr[1] = (receiver or cur) .. "."
            add_child(expr, st.name)
         end
         if assignment and i == #ch.steps then
            write_target(out, assignment, expr, rhs)
         else
            table.insert(out, cur .. " = ")
            add_child(out, expr)
            table.insert(out, "; ")
         end
      end
      if assignment then
         table.insert(out, " until true")
      else
         table.insert(out, "return " .. cur .. " end)(")
         add_child(out, ch.base)
         table.insert(out, has_va and ", ...)" or ")")
      end
      return out
   end

   local function loop_before(_, node)
      if gen_target ~= "luajit" then
         local ctx = { has_continue = false, is_repeat = node.kind == "repeat" }
         table.insert(loop_stack, ctx)
         loop_bodies[node.body] = ctx
      end
      if increment_indent then increment_indent(nil, node) end
   end

   local function drop_initial_indentation(out)
      if not out then
         return
      end
      local first = out[1]
      if type(first) == "string" then
         if first:match("^ +$") then
            table.remove(out, 1)
            drop_initial_indentation(out)
         end
      else
         drop_initial_indentation(first)
      end
   end

   local function add_block(out, block_out, top_node)
      if not block_out then
         return
      end
      if block_out.y == top_node.y then
         drop_initial_indentation(block_out)
      end

      add_child(out, block_out, " ")
      decrement_indent()
   end








   local function_indexes = {

      ["anonymous"] = { 1, 3 },
      ["record"] = { 3, 5 },
      ["local"] = { 2, 4 },
      ["global"] = { 2, 4 },
   }

   local function before_function(_, node)
      if gen_target == "5.1" then table.insert(vararg_scopes, {}) end
      if increment_indent then increment_indent(nil, node) end
   end

   local function after_function(kind)
      local arguments_index, body_index = _tl_table_unpack(function_indexes[kind])
      return function(_, node, children)
         local out = { y = node.y, h = 0 }

         if kind == "local" then
            table.insert(out, node.lj_const and gen_target == "luajit" and "const " or "local ")
         end
         table.insert(out, "function")

         if kind == "record" then
            add_child(out, children[1], " ")
            table.insert(out, node.is_method and ":" or ".")
            add_child(out, children[2])
         elseif kind ~= "anonymous" then
            add_child(out, children[1], " ")
         end
         table.insert(out, "(")


         local args = children[arguments_index]
         if kind == "record" and node.is_method then
            table.remove(args, 1)
            if args[1] == "," then
               table.remove(args, 1)
               if args[1] == " " then
                  table.remove(args, 1)
               end
            end
         end
         add_child(out, args)

         table.insert(out, ")")

         if gen_target == "5.1" then
            local scope = table.remove(vararg_scopes)
            if scope.getter then
               finish_varargs(scope)
               table.insert(children[body_index], 1, "local " .. scope.getter .. " = " .. vararg_helper .. "(...); ")
            end
         end
         add_block(out, children[body_index], node)
         add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
         return out
      end
   end

   visit_node.cbs = {
      ["macro_quote"] = {
         after = function(_, node, _children)
            assert(node.macro_quote_code, "unlowered macro quote")
            return { y = node.y, h = 0, node.macro_quote_code }
         end,
      },
      ["statements"] = {
         after = function(_, node, children)
            local out
            if opts.preserve_hashbang and node.hashbang then
               out = { y = 1, h = 0 }
               table.insert(out, node.hashbang)
            else
               out = { y = node.y, h = 0 }
            end
            local ctx = loop_bodies[node]
            local wrap_at
            local break_flag
            if ctx and ctx.has_continue and not ctx.label then
               wrap_at = 1
               if ctx.is_repeat then



                  for i, st in ipairs(node) do
                     if st.kind == "local_declaration" or st.kind == "local_function" or st.kind == "local_type" then
                        wrap_at = i + 1
                     end
                  end
               end
               if ctx.breaks then
                  break_flag = next_tmp("_tl_brk")
                  table.insert(out, "local " .. break_flag .. "; ")
                  for _, brk in ipairs(ctx.breaks) do
                     brk[1] = "do " .. break_flag .. " = true; break end"
                  end
               end
            end
            local space
            local previous_statement
            for i, child in ipairs(children) do
               local statement = node[i]
               if i == wrap_at then table.insert(child, 1, "repeat ") end
               if ctx and ctx.label and (statement.kind == "return" or statement.kind == "break") then

                  table.insert(child, 1, "do ")
                  table.insert(child, " end")
               end


               if (statement.kind == "assignment" or first_output_character(child) == "(") and previous_statement and not previous_statement.semicolon and
                  opts.preserve_newlines and child.y > out.y + out.h and first_output_character(child) == "(" then
                  table.insert(out, ";")
               end
               add_child(out, child, space, indent)
               if #child > 0 then
                  if statement.semicolon then
                     table.insert(out, ";")
                     space = " "
                  else
                     space = "; "
                  end
                  previous_statement = statement
               end
            end
            if wrap_at then
               table.insert(out, " until true")
               if break_flag then table.insert(out, "; if " .. break_flag .. " then break end") end
            elseif ctx and ctx.label then
               table.insert(out, " ::" .. ctx.label .. "::")
            end
            return out
         end,
      },
      ["local_declaration"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, node.lj_const and gen_target == "luajit" and "const " or "local ")
            for i, var in ipairs(node.vars) do
               if i > 1 then
                  add_string(out, ", ")
               end
               add_string(out, var.tk)
               if var.attribute and (gen_target == "5.4" or gen_target == "5.5") then
                  add_string(out, lua_54_attribute[var.attribute])
               end
            end
            if children[3] then
               table.insert(out, " =")
               add_child(out, children[3], " ")
            end
            return out
         end,
      },
      ["local_type"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if not node.var.elide_type then
               table.insert(out, "local")
               add_child(out, children[1], " ")
               table.insert(out, " =")
               add_child(out, children[2], " ")
            end
            return out
         end,
      },
      ["global_type"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if children[2] then
               add_child(out, children[1])
               table.insert(out, " =")
               add_child(out, children[2], " ")
            end
            return out
         end,
      },
      ["global_declaration"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if children[3] then
               add_child(out, children[1])
               table.insert(out, " =")
               add_child(out, children[3], " ")
            end
            return out
         end,
      },
      ["assignment"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            local chain = gen_target ~= "luajit" and opt_chains[children[1]] or nil
            if chain then return emit_chain(chain, node, children[3]) end

            if gen_target ~= "luajit" and node.compound then
               local parts = lhs_parts_map[children[1]]
               if parts then
                  local lhs = node.vars[1]
                  table.insert(out, "do ")
                  local obj = frame_local(lhs.e1) or local_value(out, parts.obj, "_tl_t")
                  local target = { y = node.y, h = 0, obj }
                  if parts.kind == "field" then
                     table.insert(target, ".")
                     add_child(target, parts.key)
                  else
                     local key = frame_local(lhs.e2) or local_value(out, parts.key, "_tl_k")
                     table.insert(target, "[" .. key .. "]")
                  end
                  write_target(out, node, target, children[3])
                  table.insert(out, " end")
                  return out
               else

                  add_child(out, children[1])
                  table.insert(out, " = ")
                  add_child(out, emit_binop_out(node.y, node.compound, children[1], children[3], node.exps[1].op.meta_on_operand, node.vars[1], node.exps[1].e2))
                  return out
               end
            end

            add_child(out, children[1])
            table.insert(out, " " .. (node.compound or "") .. "=")
            add_child(out, children[3], " ")
            return out
         end,
      },
      ["conditional"] = {
         after = function(_, node, children)
            if gen_target ~= "luajit" then
               local out = { y = node.y, h = 0 }
               local has_va = forward_varargs(contains_varargs(node))
               table.insert(out, has_va and "(function(...) if " or "(function() if ")
               add_child(out, children[1])
               table.insert(out, " then return (")
               add_child(out, children[2])
               table.insert(out, ") else return (")
               add_child(out, children[3])
               table.insert(out, has_va and ") end end)(...)" or ") end end)()")
               return out
            end
            local out = { y = node.y, h = 0, "(" }
            add_child(out, children[1])
            table.insert(out, " ? (")
            add_child(out, children[2])
            table.insert(out, ") : ")
            add_child(out, children[3])
            table.insert(out, ")")
            return out
         end,
      },
      ["if"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            for i, child in ipairs(children) do
               add_child(out, child, i > 1 and " ", child.y ~= node.y and indent)
            end
            add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
            return out
         end,
      },
      ["if_block"] = {
         before = increment_indent,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if node.if_block_n == 1 then
               table.insert(out, "if")
            elseif not node.exp then
               table.insert(out, "else")
            else
               table.insert(out, "elseif")
            end
            if node.exp then
               add_child(out, children[1], " ")
               table.insert(out, " then")
            end

            add_block(out, children[2], node)
            return out
         end,
      },
      ["while"] = {
         before = loop_before,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "while")
            add_child(out, children[1], " ")
            table.insert(out, " do")
            if gen_target ~= "luajit" then table.remove(loop_stack) end
            add_block(out, children[2], node)
            add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
            return out
         end,
      },
      ["repeat"] = {
         before = loop_before,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "repeat")
            if gen_target ~= "luajit" then table.remove(loop_stack) end
            add_block(out, children[1], node)
            add_child(out, { y = node.yend, h = 0, [1] = "until " }, " ", indent)
            add_child(out, children[2])
            return out
         end,
      },
      ["do"] = {
         before = increment_indent,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "do")
            add_block(out, children[1], node)
            add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
            return out
         end,
      },
      ["forin"] = {
         before = loop_before,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "for")
            add_child(out, children[1], " ")
            table.insert(out, " in")
            add_child(out, children[2], " ")
            table.insert(out, " do")
            if gen_target ~= "luajit" then table.remove(loop_stack) end
            add_block(out, children[3], node)
            add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
            return out
         end,
      },
      ["fornum"] = {
         before = loop_before,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "for")
            add_child(out, children[1], " ")
            table.insert(out, " =")
            add_child(out, children[2], " ")
            table.insert(out, ",")
            add_child(out, children[3], " ")
            if children[4] then
               table.insert(out, ",")
               add_child(out, children[4], " ")
            end
            table.insert(out, " do")
            if gen_target ~= "luajit" then table.remove(loop_stack) end
            add_block(out, children[5], node)
            add_child(out, { y = node.yend, h = 0, [1] = "end" }, " ", indent)
            return out
         end,
      },
      ["return"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "return")
            if #children[1] > 0 then
               add_child(out, children[1], " ")
            end
            return out
         end,
      },
      ["break"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0, "break" }
            local ctx = loop_stack[#loop_stack]
            if ctx and gen_target == "5.1" then
               ctx.breaks = ctx.breaks or {}
               table.insert(ctx.breaks, out)
            end
            return out
         end,
      },
      ["variable_list"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            local space
            for i, child in ipairs(children) do
               if i > 1 then
                  table.insert(out, ",")
                  space = " "
               end
               add_child(out, child, space, child.y ~= node.y and indent)
            end
            if gen_target ~= "luajit" and #children == 1 then
               if opt_chains[children[1]] then
                  opt_chains[out] = opt_chains[children[1]]
               end
               if lhs_parts_map[children[1]] then
                  lhs_parts_map[out] = lhs_parts_map[children[1]]
               end
            end
            return out
         end,
      },
      ["literal_table"] = {
         before = increment_indent and function(_, node)
            if node[1] and node[1].y ~= node.y then
               increment_indent(_, node)
            end
         end,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if #children == 0 then
               table.insert(out, "{}")
               return out
            end
            table.insert(out, "{")
            local n = #children
            for i, child in ipairs(children) do
               add_child(out, child, " ", child.y ~= node.y and indent)
               if i < n or node.yend ~= node.y then
                  table.insert(out, ",")
               end
            end
            if increment_indent and node[1] and node[1].y ~= node.y then
               decrement_indent()
            end
            add_child(out, { y = node.yend, h = 0, [1] = "}" }, " ", indent)
            return out
         end,
      },
      ["literal_table_item"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if node.key_parsed ~= "implicit" then
               if node.key_parsed == "short" then
                  children[1][1] = children[1][1]:sub(2, -2)
                  add_child(out, children[1])
                  table.insert(out, " = ")
               else
                  table.insert(out, "[")
                  if node.key_parsed == "long" and node.key.is_longstring then
                     table.insert(children[1], 1, " ")
                     table.insert(children[1], " ")
                  end
                  add_child(out, children[1])
                  table.insert(out, "] = ")
               end
            end
            add_child(out, children[2])
            return out
         end,
      },
      ["local_macroexp"] = {
         before = increment_indent,
         after = function(_, node, _children)
            return { y = node.y, h = 0 }
         end,
      },
      ["local_function"] = {
         before = before_function,
         after = after_function("local"),
      },
      ["global_function"] = {
         before = before_function,
         after = after_function("global"),
      },
      ["record_function"] = {
         before = before_function,
         after = after_function("record"),
      },
      ["function"] = {
         before = before_function,
         after = after_function("anonymous"),
      },
      ["paren"] = {
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "(")
            add_child(out, children[1], "", indent)
            table.insert(out, ")")
            return out
         end,
      },
      ["typeof_expression"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0, "nil" }
            if node.typeof_description then
               out[1] = require("teal.reflection").encode(node.typeof_description)
               typeof_outputs = typeof_outputs or {}
               typeof_outputs[#typeof_outputs + 1] = out
            end
            return out
         end,
      },
      ["op"] = {
         before = function(_, node)
            if gen_target ~= "luajit" and node.optional_chain and node.e1.optional_chain then
               chain_continues[node.e1] = true
            end
         end,
         after = function(_, node, children)
            local out = { y = node.y, h = 0 }
            if node.compound_value then
               return children[3]
            end
            if gen_target ~= "luajit" then
               if node.op.op == "??" then
                  local has_va = forward_varargs(contains_varargs(node.e2))
                  local value = next_tmp("_tl_v")
                  table.insert(out, "(function(" .. value .. (has_va and ", ...) " or ") "))
                  table.insert(out, "if " .. value .. " ~= nil then return " .. value .. " end; return (")
                  add_child(out, children[3])
                  table.insert(out, ") end)(")
                  add_child(out, children[1])
                  table.insert(out, has_va and ", ...)" or ")")
                  return out
               elseif node.op.op == "~>>" or (gen_target == "5.1" and bit_names[node.op.op]) then
                  return emit_bit(node.y, node.op.op, children[1], children[3], node.op.meta_on_operand, node.e1, node.e2)
               elseif node.optional_chain then
                  if node.op.op == ":" then
                     local mr = { recv = children[1], name = children[3], safe = node.safe_navigation == true }
                     method_recvs[out] = mr
                     return out
                  end
                  local mr = node.op.op == "@funcall" and method_recvs[children[1]] or nil
                  local prev_base = mr and mr.recv or children[1]
                  local prev_chain = opt_chains[prev_base]
                  local steps = prev_chain and prev_chain.steps or {}
                  local base_out = prev_chain and prev_chain.base or prev_base
                  local has_va = (prev_chain and prev_chain.has_va) or contains_varargs(node.e2)
                  if mr then
                     table.insert(steps, {
                        kind = "method_call",
                        safe = mr.safe,
                        safe_call = node.safe_navigation == true,
                        name = mr.name,
                        args = children[3],
                     })
                  elseif node.op.op == "@funcall" then
                     table.insert(steps, {
                        kind = "call",
                        safe = node.safe_navigation == true,
                        args = children[3],
                     })
                  elseif node.op.op == "@index" then
                     table.insert(steps, {
                        kind = "index",
                        safe = node.safe_navigation == true,
                        key = children[3],
                        key_node = node.e2,
                     })
                  else

                     table.insert(steps, {
                        kind = "field",
                        safe = node.safe_navigation == true,
                        name = children[3],
                     })
                  end
                  local base_node = prev_chain and prev_chain.base_node or (mr and node.e1.e1 or node.e1)
                  local chain = { base = base_out, base_node = base_node, steps = steps, has_va = has_va, y = node.y }
                  local mat = (chain_continues[node] or node.is_lvalue) and out or emit_chain(chain)
                  opt_chains[mat] = chain
                  return mat
               end
            end
            if node.safe_navigation then
               table.insert(children[1], "?.")
            end
            if node.op.op == "@funcall" then
               add_child(out, children[1], "", indent)
               table.insert(out, "(")
               add_child(out, children[3], "", indent)
               table.insert(out, ")")
            elseif node.op.op == "@index" then
               add_child(out, children[1], "", indent)
               table.insert(out, "[")
               if starts_with_longstring(node.e2) then
                  table.insert(children[3], 1, " ")
                  table.insert(children[3], " ")
               end
               add_child(out, children[3], "", indent)
               table.insert(out, "]")
               if gen_target ~= "luajit" then
                  lhs_parts_map[out] = { kind = "index", obj = children[1], key = children[3] }
               end
            elseif node.op.op == "as" then
               add_child(out, children[1], "", indent)
            elseif node.op.op == "is" then
               local ct = node.e2.casttype
               while ct.typename == "nominal" and ct.resolved do
                  ct = ct.resolved
               end
               if ct.typename == "integer" then
                  table.insert(out, "math.type(")
                  add_child(out, children[1], "", indent)
                  table.insert(out, ") == \"integer\"")
               elseif ct.typename == "nil" then
                  add_child(out, children[1], "", indent)
                  table.insert(out, " == nil")
               else
                  table.insert(out, "type(")
                  add_child(out, children[1], "", indent)
                  table.insert(out, ") == \"")
                  add_child(out, children[3], "", indent)
                  table.insert(out, "\"")
               end
            elseif spaced_op[node.op.arity][node.op.op] or tight_op[node.op.arity][node.op.op] then
               local space = spaced_op[node.op.arity][node.op.op] and " " or ""
               if children[2] and node.op.prec > tonumber(children[2]) then
                  table.insert(children[1], 1, "(")
                  table.insert(children[1], ")")
               end
               if node.op.arity == 1 then
                  table.insert(out, node.op.op)
                  add_child(out, children[1], space, indent)
               elseif node.op.arity == 2 then
                  add_child(out, children[1], "", indent)
                  if space == " " then
                     table.insert(out, " ")
                  end
                  table.insert(out, node.safe_navigation and node.op.op == "." and "" or node.op.op)
                  if children[4] and node.op.prec > tonumber(children[4]) then
                     table.insert(children[3], 1, "(")
                     table.insert(children[3], ")")
                  end
                  add_child(out, children[3], space, indent)
                  if gen_target ~= "luajit" and node.op.op == ":" then
                     method_recvs[out] = { recv = children[1], name = children[3], safe = false }
                  elseif gen_target ~= "luajit" and node.op.op == "." then
                     lhs_parts_map[out] = { kind = "field", obj = children[1], key = children[3] }
                  end
               end
            else
               error("unknown node op " .. node.op.op)
            end
            return out
         end,
      },
      ["newtype"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0 }
            local nt = node.newtype
            if nt.typename == "typedecl" then
               local def = nt.def
               if def.fields then
                  table.insert(out, print_record_def(def))
               elseif def.typename == "nominal" then
                  table.insert(out, table.concat(def.names, "."))
               else
                  table.insert(out, "{}")
               end
            end
            return out
         end,
      },
      ["goto"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "goto ")
            table.insert(out, node.label)
            return out
         end,
      },
      ["label"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0 }
            table.insert(out, "::")
            table.insert(out, node.label)
            table.insert(out, "::")
            return out
         end,
      },
      ["string"] = {
         after = function(_, node, children)






            if node.tk:sub(1, 1) == "[" or gen_target ~= "5.1" or not node.tk:find("\\", 1, true) then
               return emit_exactly(nil, node, children)
            end

            local str = node.tk
            local replaced = {}

            local i = 1
            local currstrstart = 1
            while true do
               local slashpos = str:find("\\", i)
               if not slashpos then break end
               local nextc = str:sub(slashpos + 1, slashpos + 1)
               if nextc == "z" then
                  table.insert(replaced, str:sub(currstrstart, slashpos - 1))
                  local wsend = str:find("%S", slashpos + 2)
                  currstrstart = wsend
                  i = currstrstart
               elseif nextc == "x" then
                  table.insert(replaced, str:sub(currstrstart, slashpos - 1))
                  local digits = str:sub(slashpos + 2, slashpos + 3)
                  local byte = tonumber(digits, 16)
                  table.insert(replaced, string.format("\\%03d", byte))
                  currstrstart = slashpos + 4
                  i = currstrstart
               elseif nextc == "u" then
                  table.insert(replaced, str:sub(currstrstart, slashpos - 1))
                  local _, e, hex_digits = str:find("{(.-)}", slashpos + 2)
                  local codepoint = tonumber(hex_digits, 16)
                  local sequence = utf8.char(codepoint)
                  table.insert(replaced, (sequence:gsub(".", function(c)
                     return ("\\%03d"):format(string.byte(c))
                  end)))
                  currstrstart = e + 1
                  i = currstrstart
               else
                  i = slashpos + 2
               end
            end
            if currstrstart <= #str then
               table.insert(replaced, str:sub(currstrstart))
            end

            local h = 0
            local finalstr = table.concat(replaced)
            for _ in finalstr:gmatch("\n") do
               h = h + 1
            end
            return {
               y = node.y,
               h = h,
               finalstr,
            }
         end,
      },

      ["continue"] = {
         after = function(_, node, _children)
            if gen_target ~= "luajit" then
               local ctx = loop_stack[#loop_stack]
               if ctx then
                  ctx.has_continue = true
                  if gen_target ~= "5.1" then
                     ctx.label = ctx.label or next_tmp("_tl_continue")
                     return { y = node.y, h = 0, "goto " .. ctx.label }
                  end
               end
               return { y = node.y, h = 0, "do break end" }
            end
            return { y = node.y, h = 0, node.tk }
         end,
      },
      ["variable"] = emit_exactly_visitor_cbs,
      ["identifier"] = emit_exactly_visitor_cbs,
      ["number"] = { after = emit_number },
      ["integer"] = { after = emit_number },
      ["nil"] = emit_exactly_visitor_cbs,
      ["boolean"] = emit_exactly_visitor_cbs,
      ["..."] = {
         after = function(_, node)
            local out = { y = node.y, h = 0, "..." }
            if gen_target == "5.1" then
               local scope = vararg_scopes[#vararg_scopes]
               scope.uses = scope.uses or {}
               table.insert(scope.uses, out)
            end
            return out
         end,
      },
      ["argument"] = {
         after = function(_, node, _children)
            local out = { y = node.y, h = 0 }
            add_string(out, node.tk)
            if node.name and gen_target == "5.5" then
               add_string(out, node.name.tk)
            end
            return out
         end,
      },
      ["type_identifier"] = emit_exactly_visitor_cbs,

      ["cast"] = emit_nothing_visitor_cbs,
      ["pragma"] = emit_nothing_visitor_cbs,
   }

   local visit_type = {}
   visit_type.cbs = {}
   local default_type_visitor = {
      after = function(_, typ, _children)
         local out = { y = typ.y or -1, h = 0 }
         local r = typ.typename == "nominal" and typ.resolved or typ
         local lua_type = types.lua_primitives[r.typename] or "table"
         if r.fields and r.is_userdata then
            lua_type = "userdata"
         end
         table.insert(out, lua_type)
         return out
      end,
   }

   visit_type.cbs["string"] = default_type_visitor
   visit_type.cbs["typedecl"] = default_type_visitor
   visit_type.cbs["typevar"] = default_type_visitor
   visit_type.cbs["typearg"] = default_type_visitor
   visit_type.cbs["function"] = default_type_visitor
   visit_type.cbs["thread"] = default_type_visitor
   visit_type.cbs["array"] = default_type_visitor
   visit_type.cbs["map"] = default_type_visitor
   visit_type.cbs["tupletable"] = default_type_visitor
   visit_type.cbs["record"] = default_type_visitor
   visit_type.cbs["enum"] = default_type_visitor
   visit_type.cbs["boolean"] = default_type_visitor
   visit_type.cbs["nil"] = default_type_visitor
   visit_type.cbs["number"] = default_type_visitor
   visit_type.cbs["integer"] = default_type_visitor
   visit_type.cbs["union"] = default_type_visitor
   visit_type.cbs["nominal"] = default_type_visitor
   visit_type.cbs["typeof"] = default_type_visitor
   visit_type.cbs["emptytable"] = default_type_visitor
   visit_type.cbs["literal_table_item"] = default_type_visitor
   visit_type.cbs["unresolved_emptytable_value"] = default_type_visitor
   visit_type.cbs["tuple"] = default_type_visitor
   visit_type.cbs["poly"] = default_type_visitor
   visit_type.cbs["any"] = default_type_visitor
   visit_type.cbs["unknown"] = default_type_visitor
   visit_type.cbs["invalid"] = default_type_visitor
   visit_type.cbs["none"] = default_type_visitor

   visit_node.cbs["expression_list"] = visit_node.cbs["variable_list"]
   visit_node.cbs["argument_list"] = visit_node.cbs["variable_list"]

   local out = traversal.traverse_nodes(nil, ast, visit_node, visit_type)

   if gen_error then return nil, gen_error end

   local code
   if opts.preserve_newlines then
      code = { y = 1, h = 0 }
      add_child(code, out)
   else
      code = out
   end
   local root = vararg_scopes[1]
   local forward = ast.kind ~= "statements" and (bitlib ~= nil or typeof_outputs ~= nil or vararg_helper ~= nil) and
   forward_varargs(contains_varargs(ast))
   finish_varargs(root)

   local parts = {}
   append_output(code, parts)
   local body = table.concat(parts)
   local names, factories = {}, {}
   local function bind_helper(name, factory)
      table.insert(names, name)
      table.insert(factories, factory)
   end
   if typeof_outputs then
      local name = "__tl_typeof"
      local suffix = 0
      while body:find(name, 1, true) do
         suffix = suffix + 1
         name = "__tl_typeof_" .. tostring(suffix)
      end
      for _, output in ipairs(typeof_outputs) do
         output[1] = output[1]:gsub("%z", name)
      end
      parts = {}
      append_output(code, parts)
      body = table.concat(parts)
      bind_helper(name, require("teal.reflection").factory)
   end
   if bitlib then bind_helper(bitlib, bit_factory(used_bits)) end
   if vararg_helper then bind_helper(vararg_helper, vararg_factory) end
   if root.getter then
      local factory = ast.kind == "statements" and vararg_helper or vararg_factory
      bind_helper(root.getter, factory .. "(...)")
   end
   if #names > 0 then
      if ast.kind ~= "statements" then
         if forward then bind_helper("...", "...") end
         body = "(function(" .. table.concat(names, ", ") .. ") return " .. body .. " end)(" .. table.concat(factories, ", ") .. ")"
      else
         local init = {}
         for i, name in ipairs(names) do init[i] = "local " .. name .. " = " .. factories[i] .. "; " end
         local prefix = table.concat(init)
         if opts.preserve_hashbang and ast.hashbang then
            local start = #ast.hashbang + 1
            if body:sub(start, start) == "\n" then start = start + 1 end
            body = ast.hashbang .. "\n" .. prefix .. body:sub(start)
         else
            body = prefix .. body
         end
      end
   end
   return (body:gsub(" *\n", "\n"))
end

return lua_generator
