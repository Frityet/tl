local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local assert = _tl_compat and _tl_compat.assert or assert; local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local math = _tl_compat and _tl_compat.math or math; local pairs = _tl_compat and _tl_compat.pairs or pairs; local string = _tl_compat and _tl_compat.string or string; local table = _tl_compat and _tl_compat.table or table
local tldebug = require("teal.debug")
tldebug.stop_tracing(true, true)
local TL_DEBUG = tldebug.TL_DEBUG











local types = { GenericType = {}, StringType = {}, IntegerType = {}, NumberType = {}, BooleanType = {}, BooleanContextType = {}, TypeDeclType = {}, LiteralTableItemType = {}, NominalType = {}, TypeofType = {}, SelfType = {}, ArrayType = {}, RecordType = {}, InterfaceType = {}, InvalidType = {}, UnknownType = {}, TupleType = {}, UnresolvedTypeArgType = {}, UnresolvableTypeArgType = {}, TypeVarType = {}, PackExpansionType = {}, MapType = {}, NilType = {}, EmptyTableType = {}, UnresolvedEmptyTableValueType = {}, FunctionType = {}, UnionType = {}, TupleTableType = {}, PolyType = {}, EnumType = {} }



















































































































































































































































































































































































































































function is_numeric_type(t)
   return t.typename == "number" or t.typename == "integer"
end

types.lua_primitives = {
   ["function"] = "function",
   ["enum"] = "string",
   ["boolean"] = "boolean",
   ["string"] = "string",
   ["nil"] = "nil",
   ["number"] = "number",
   ["integer"] = "number",
   ["thread"] = "thread",
}

local simple_types = {
   ["nil"] = true,
   ["any"] = true,
   ["number"] = true,
   ["string"] = true,
   ["thread"] = true,
   ["boolean"] = true,
   ["integer"] = true,
   ["self"] = true,
}


local no_nested_types = {
   ["string"] = true,
   ["number"] = true,
   ["integer"] = true,
   ["boolean"] = true,
   ["thread"] = true,
   ["any"] = true,
   ["enum"] = true,
   ["nil"] = true,
   ["unknown"] = true,
}

local table_types = {
   ["array"] = true,
   ["map"] = true,
   ["record"] = true,
   ["interface"] = true,
   ["self"] = true,
   ["emptytable"] = true,
   ["tupletable"] = true,

   ["generic"] = false,
   ["typedecl"] = false,
   ["typevar"] = false,
   ["typearg"] = false,
   ["pack_expansion"] = false,
   ["function"] = false,
   ["enum"] = false,
   ["boolean"] = false,
   ["string"] = false,
   ["nil"] = false,
   ["thread"] = false,
   ["userdata"] = false,
   ["number"] = false,
   ["integer"] = false,
   ["union"] = false,
   ["nominal"] = false,
   ["typeof"] = false,
   ["literal_table_item"] = false,
   ["unresolved_emptytable_value"] = false,
   ["unresolved_typearg"] = false,
   ["unresolvable_typearg"] = false,
   ["circular_require"] = false,
   ["boolean_context"] = false,
   ["tuple"] = false,
   ["poly"] = false,
   ["any"] = false,
   ["unknown"] = false,
   ["invalid"] = false,
   ["none"] = false,
   ["*"] = false,
}

local show_type

local function is_unknown(t)
   return t.typename == "unknown" or
   t.typename == "unresolved_emptytable_value"
end

local function show_typevar(typevar, what)
   return TL_DEBUG and
   (what .. " " .. typevar) or
   typevar:gsub("@.*", "")
end

local function show_fields(t, show)
   if t.declname then
      return " " .. t.declname
   end

   local out = {}
   table.insert(out, " (")
   if t.elements then
      table.insert(out, "{" .. show(t.elements) .. "}")
   end
   if t.types then
      local tuple_types = {}
      for _, child in ipairs(t.types) do
         table.insert(tuple_types, show(child))
      end
      table.insert(out, "{" .. table.concat(tuple_types, ", ") .. "}")
   end
   local fs = {}
   for _, k in ipairs(t.field_order) do
      local v = t.fields[k]
      table.insert(fs, k .. ": " .. show(v))
   end
   table.insert(out, table.concat(fs, "; "))
   table.insert(out, ")")
   return table.concat(out)
end

local function show_type_base(t, short, seen)

   if seen[t] then
      return seen[t]
   end
   seen[t] = "..."

   local function show(typ)
      return show_type(typ, short, seen)
   end

   if t.typename == "nominal" then
      local ret
      if t.typevals then
         local out = { table.concat(t.names, "."), "<" }
         local vals = {}
         for _, v in ipairs(t.typevals) do
            table.insert(vals, show(v))
         end
         table.insert(out, table.concat(vals, ", "))
         table.insert(out, ">")
         ret = table.concat(out)
      else
         ret = table.concat(t.names, ".")
      end
      if TL_DEBUG then
         ret = "nominal " .. ret
      end
      return ret
   elseif t.typename == "self" then
      if t.display_type then
         local ret = show_type_base(t.display_type, short, seen)
         if TL_DEBUG then
            ret = "self " .. ret
         end
         return ret
      end
      return "self"
   elseif t.typename == "tuple" then
      local out = {}
      for _, v in ipairs(t.tuple) do
         table.insert(out, show(v))
      end
      local list = table.concat(out, ", ")
      if t.is_va then
         list = list .. "..."
      end
      if short then
         return list
      end
      return "(" .. list .. ")"
   elseif t.typename == "tupletable" then
      local out = {}
      for _, v in ipairs(t.types) do
         table.insert(out, show(v))
      end
      return "{" .. table.concat(out, ", ") .. "}"
   elseif t.typename == "poly" then
      local out = {}
      for _, v in ipairs(t.types) do
         table.insert(out, show(v))
      end
      return "polymorphic function (with types " .. table.concat(out, " and ") .. ")"
   elseif t.typename == "union" then
      local out = {}
      for _, v in ipairs(t.types) do
         table.insert(out, show(v))
      end
      return table.concat(out, " | ")
   elseif t.typename == "emptytable" then
      return "{}"
   elseif t.typename == "map" then
      return "{" .. show(t.keys) .. " : " .. show(t.values) .. "}"
   elseif t.typename == "array" then
      return "{" .. show(t.elements) .. "}"
   elseif t.typename == "enum" then
      return t.declname or "enum"
   elseif t.fields then
      return short and (t.declname or t.typename) or t.typename .. show_fields(t, show)
   elseif t.typename == "function" then
      local out = { "function(" }
      local args = {}
      for i, v in ipairs(t.args.tuple) do
         local optional = i > t.min_arity and not (v.typename == "pack_expansion")
         table.insert(args, ((i == #t.args.tuple and t.args.is_va) and "...: " or
         optional and "? " or
         "") .. show(v))
      end
      table.insert(out, table.concat(args, ", "))
      table.insert(out, ")")
      if t.rets.tuple and #t.rets.tuple > 0 then
         table.insert(out, ": ")
         local rets = {}
         if #t.rets.tuple > 1 then
            table.insert(out, "(")
         end
         for i, v in ipairs(t.rets.tuple) do
            table.insert(rets, show(v) .. (i == #t.rets.tuple and t.rets.is_va and "..." or ""))
         end
         table.insert(out, table.concat(rets, ", "))
         if #t.rets.tuple > 1 then
            table.insert(out, ")")
         end
      end
      return table.concat(out)
   elseif t.typename == "generic" then
      local out = {}
      local name, rest
      local tt = t.t
      if tt.typename == "record" or tt.typename == "interface" or tt.typename == "function" then
         name, rest = show(tt):match("^(%a+)(.*)")
         table.insert(out, name)
      else
         rest = " " .. show(tt)
         table.insert(out, "generic")
      end
      table.insert(out, "<")
      local typeargs = {}
      for _, v in ipairs(t.typeargs) do
         table.insert(typeargs, show(v))
      end
      table.insert(out, table.concat(typeargs, ", "))
      table.insert(out, ">")
      table.insert(out, rest)
      return table.concat(out)
   elseif t.typename == "string" then
      if short then
         return "string"
      else
         return t.typename ..
         (t.literal and string.format(" %q", t.literal) or "")
      end
   elseif t.typename == "number" then
      if short then
         return t.typename
      else
         local lit = t.literal ~= nil and (" " .. tostring(t.literal)) or ""
         return t.typename .. lit
      end
   elseif t.typename == "integer" then
      if short then
         return t.typename
      else
         local lit = t.literal ~= nil and (" " .. tostring(t.literal)) or ""
         return t.typename .. lit
      end
   elseif t.typename == "boolean" then
      if short then
         return t.typename
      else
         local lit = t.literal ~= nil and (" " .. tostring(t.literal)) or ""
         return t.typename .. lit
      end
   elseif t.typename == "thread" then
      return t.typename
   elseif t.typename == "typevar" then
      return show_typevar(t.typevar, "typevar")
   elseif t.typename == "typearg" then
      local out = (t.is_pack and "..." or "") .. show_typevar(t.typearg, "typearg")
      if t.constraint then
         out = out .. " is " .. show(t.constraint)
      end
      return out
   elseif t.typename == "pack_expansion" then
      return show(t.pattern) .. "..."
   elseif t.typename == "unresolvable_typearg" then
      return show_typevar(t.typearg, "typearg") .. " (unresolved generic)"
   elseif is_unknown(t) then
      return "<unknown type>"
   elseif t.typename == "invalid" then
      return "<invalid type>"
   elseif t.typename == "any" then
      return "<any type>"
   elseif t.typename == "nil" then
      return "nil"
   elseif t.typename == "boolean_context" then
      return "boolean"
   elseif t.typename == "none" then
      return ""
   elseif t.typename == "typedecl" then
      return (t.is_alias and "type alias to " or "type ") .. show(t.def)
   else
      return "<" .. t.typename .. ">"
   end
end

local function inferred_msg(t, prefix)
   return " (" .. (prefix or "") .. "inferred at " .. t.inferred_at.f .. ":" .. t.inferred_at.y .. ":" .. t.inferred_at.x .. ")"
end

show_type = function(t, short, seen)
   seen = seen or {}
   if seen[t] then
      return seen[t]
   end
   local ret = show_type_base(t, short, seen)
   if t.inferred_at then
      ret = ret .. inferred_msg(t)
   end
   seen[t] = ret
   return ret
end

local type_mt = {
   __tostring = function(t)
      return show_type(t)
   end,
}


local fresh_typevar_ctr = 1
local fresh_typeid_ctr = 0

local function new_typeid()
   fresh_typeid_ctr = fresh_typeid_ctr + 1
   return fresh_typeid_ctr
end

local function a_type(w, typename, t)
   t.typeid = new_typeid()
   t.f = w.f
   t.x = w.x
   t.y = w.y
   t.typename = typename
   do
      local ty = t
      setmetatable(ty, type_mt)
   end
   return t
end

local function a_function(w, t)
   assert(t.min_arity)
   return a_type(w, "function", t)
end





local function a_vararg(w, t)
   local typ = a_type(w, "tuple", { tuple = t })
   typ.is_va = true
   return typ
end

local function raw_type(f, y, x, typename)

   return setmetatable({
      typeid = new_typeid(),
      f = f,
      x = x,
      y = y,
      typename = typename,
   }, type_mt)
end

local function shallow_copy_new_type(t)
   local copy = {}
   for k, v in pairs(t) do
      copy[k] = v
   end
   copy.typeid = new_typeid()
   do
      local ty = copy
      setmetatable(ty, type_mt)
   end
   return copy
end

local function edit_type(w, t, typename)
   t.typeid = new_typeid()
   t.f = w.f
   t.x = w.x
   t.y = w.y
   t.typename = typename
   setmetatable(t, type_mt)
   return t
end

local function type_for_union(t)
   if t.typename == "typedecl" then
      return type_for_union(t.def)
   elseif t.typename == "tuple" then
      return type_for_union(t.tuple[1]), t.tuple[1]
   elseif t.typename == "nominal" then
      local typedecl = t.found
      if not typedecl then
         return "invalid"
      end
      return type_for_union(typedecl)
   elseif t.fields then
      if t.is_userdata then
         return "userdata", t
      end
      return "table", t
   elseif t.typename == "generic" then
      return type_for_union(t.t)
   elseif table_types[t.typename] then
      return "table", t
   else
      return t.typename, t
   end
end

function types.is_valid_union(typ)


   local n_table_types = 0
   local n_table_is_types = 0
   local n_function_types = 0
   local n_userdata_types = 0
   local n_userdata_is_types = 0
   local n_string_enum = 0
   local has_primitive_string_type = false
   for _, t in ipairs(typ.types) do
      local ut, rt = type_for_union(t)
      if ut == "userdata" then
         assert(rt.fields)
         if rt.meta_fields and rt.meta_fields["__is"] then
            n_userdata_is_types = n_userdata_is_types + 1
            if n_userdata_types > 0 then
               return false, "cannot mix userdata types with and without __is metamethod: %s"
            end
         else
            n_userdata_types = n_userdata_types + 1
            if n_userdata_types > 1 then
               return false, "cannot discriminate a union between multiple userdata types: %s"
            end
            if n_userdata_is_types > 0 then
               return false, "cannot mix userdata types with and without __is metamethod: %s"
            end
         end
      elseif ut == "table" then
         if rt.fields and rt.meta_fields and rt.meta_fields["__is"] then
            n_table_is_types = n_table_is_types + 1
            if n_table_types > 0 then
               return false, "cannot mix table types with and without __is metamethod: %s"
            end
         else
            n_table_types = n_table_types + 1
            if n_table_types > 1 then
               return false, "cannot discriminate a union between multiple table types: %s"
            end
            if n_table_is_types > 0 then
               return false, "cannot mix table types with and without __is metamethod: %s"
            end
         end
      elseif ut == "function" then
         n_function_types = n_function_types + 1
         if n_function_types > 1 then
            return false, "cannot discriminate a union between multiple function types: %s"
         end
      elseif ut == "enum" or (ut == "string" and not has_primitive_string_type) then
         n_string_enum = n_string_enum + 1
         if n_string_enum > 1 then
            return false, "cannot discriminate a union between multiple string/enum types: %s"
         end
         if ut == "string" then
            has_primitive_string_type = true
         end
      elseif ut == "invalid" then
         return false, nil
      end
   end
   return true
end

function types.error(msg, t1, t2, t3)
   local s1, s2, s3
   if t1.typename == "invalid" then
      return nil
   end
   s1 = show_type(t1)
   if t2 then
      if t2.typename == "invalid" then
         return nil
      end
      s2 = show_type(t2)
   end
   if t3 then
      if t3.typename == "invalid" then
         return nil
      end
      s3 = show_type(t3)
   end
   msg = msg:format(s1, s2, s3)
   return {
      msg = msg,
      x = t1.x,
      y = t1.y,
      filename = t1.f,
   }
end

local function fixed_arguments(args)
   local count = #args.tuple
   if args.has_pack then
      for _, parameter in ipairs(args.tuple) do
         if parameter.typename == "pack_expansion" then count = count - 1 end
      end
   end
   return count
end

types.map = function(self, ty, fns)
   if no_nested_types[ty.typename] or (ty.typename == "nominal" and not ty.typevals) then
      return ty
   end
   local errs
   local seen = {}
   local resolve

   local function resolve_list(list, same)
      local out = {}
      local has_pack
      for _, t in ipairs(list) do
         local item
         item, same = resolve(t, same)
         if t.typename == "pack_expansion" and item.typename == "tuple" then
            for _, member in ipairs(item.tuple) do
               out[#out + 1] = member
               if member.typename == "pack_expansion" then has_pack = true end
            end
         else
            out[#out + 1] = item
            if item.typename == "pack_expansion" then has_pack = true end
         end
      end
      return out, same, has_pack
   end

   resolve = function(t, all_same)

      local typename = t.typename
      if no_nested_types[typename] or (t.typename == "nominal" and not t.typevals) then
         return t, all_same
      end

      local cached = seen[t]
      if cached then
         return cached, all_same
      end

      local fn = fns[typename]
      if fn then
         local rt, is_resolved = fn(self, t, resolve)
         if rt ~= t then
            if is_resolved then
               seen[t] = rt
               return rt, false
            end
            return resolve(rt, false)
         end
      end

      local copy = setmetatable({ typename = t.typename, f = t.f, x = t.x, y = t.y }, type_mt)
      seen[t] = copy
      local same = true

      if t.typename == "generic" then
         local mapped = copy

         local ct = {}
         for i, tf in ipairs(t.typeargs) do
            ct[i], same = resolve(tf, same)
         end
         mapped.typeargs = ct
         mapped.t, same = resolve(t.t, same)
      elseif t.typename == "array" then
         local mapped = copy

         mapped.elements, same = resolve(t.elements, same)

      elseif t.typename == "typearg" then
         local mapped = copy
         mapped.typearg = t.typearg
         mapped.is_pack = t.is_pack
         if t.constraint then
            mapped.constraint, same = resolve(t.constraint, same)
         end
      elseif t.typename == "unresolvable_typearg" then
         local mapped = copy
         mapped.typearg = t.typearg
      elseif t.typename == "unresolved_emptytable_value" then
         local mapped = copy
         mapped.emptytable_type = t.emptytable_type
      elseif t.typename == "typevar" then
         local mapped = copy
         mapped.typevar = t.typevar
         mapped.is_pack = t.is_pack
         if t.constraint then
            mapped.constraint, same = resolve(t.constraint, same)
         end
      elseif t.typename == "typedecl" then
         local mapped = copy
         mapped.def, same = resolve(t.def, same)
         mapped.is_alias = t.is_alias
         mapped.is_nested_alias = t.is_nested_alias
      elseif t.typename == "nominal" then
         local mapped = copy
         mapped.names = t.names
         mapped.typevals, same = resolve_list(t.typevals, same)
         mapped.found = t.found
      elseif t.typename == "pack_expansion" then
         local mapped = copy
         mapped.pattern, same = resolve(t.pattern, same)
         if t.parameter then
            mapped.parameter, same = resolve(t.parameter, same)
         end
         mapped.variadic = t.variadic
      elseif t.typename == "function" then
         local mapped = copy
         mapped.macroexp = t.macroexp
         mapped.min_arity = t.min_arity
         mapped.opt_args = t.opt_args
         mapped.is_method = t.is_method
         mapped.is_record_function = t.is_record_function
         mapped.args, same = resolve(t.args, same)
         mapped.rets, same = resolve(t.rets, same)
         if t.yields then mapped.yields, same = resolve(t.yields, same) end
         if t.args.has_pack then
            local fixed = fixed_arguments(mapped.args)
            if fixed > fixed_arguments(t.args) then
               mapped.min_arity = fixed
            end
         end
         mapped.special_function_handler = t.special_function_handler
      elseif t.fields then
         local mapped = copy
         mapped.declname = t.declname


         if t.elements then
            mapped.elements, same = resolve(t.elements, same)
         end


         if t.types then
            mapped.types = {}
            for i, v in ipairs(t.types) do
               mapped.types[i], same = resolve(v, same)
            end
         end

         if t.interface_list then
            mapped.interface_list = {}
            for i, v in ipairs(t.interface_list) do
               mapped.interface_list[i], same = resolve(v, same)
            end
         end

         mapped.is_userdata = t.is_userdata

         mapped.fields = {}
         mapped.field_order = {}
         for i, k in ipairs(t.field_order) do
            mapped.field_order[i] = k
            mapped.fields[k], same = resolve(t.fields[k], same)
         end

         if t.meta_fields then
            mapped.meta_fields = {}
            mapped.meta_field_order = {}
            for i, k in ipairs(t.meta_field_order) do
               mapped.meta_field_order[i] = k
               mapped.meta_fields[k], same = resolve(t.meta_fields[k], same)
            end
         end
      elseif t.typename == "map" then
         local mapped = copy
         mapped.keys, same = resolve(t.keys, same)
         mapped.values, same = resolve(t.values, same)
      elseif t.typename == "union" then
         local mapped = copy
         mapped.types = {}
         for i, tf in ipairs(t.types) do
            mapped.types[i], same = resolve(tf, same)
         end

         local _, err = types.is_valid_union(mapped)
         if err then
            errs = errs or {}
            table.insert(errs, types.error(err, mapped))
         end
      elseif t.typename == "poly" then
         local mapped = copy
         mapped.types = {}
         for i, tf in ipairs(t.types) do
            mapped.types[i], same = resolve(tf, same)
         end
      elseif t.typename == "tupletable" then
         local mapped = copy
         mapped.inferred_at = t.inferred_at
         mapped.types, same = resolve_list(t.types, same)
      elseif t.typename == "tuple" then
         local mapped = copy
         mapped.is_va = t.is_va
         mapped.tuple, same, mapped.has_pack = resolve_list(t.tuple, same)
      elseif t.typename == "self" then
         local mapped = copy
         if t.display_type ~= nil then
            mapped.display_type, same = resolve(t.display_type, same)
         end
      end

      copy.typeid = same and t.typeid or new_typeid()
      return copy, same and all_same
   end

   local copy = resolve(ty, true)
   if errs then
      return a_type(ty, "invalid", {}), errs
   end

   return copy
end

do
   function types.internal_typevar_ctr()
      return fresh_typevar_ctr
   end


   local fresh_typevar_fns = {
      ["typevar"] = function(typeargs, t, resolve)
         for _, ta in ipairs(typeargs) do
            if ta.typearg == t.typevar then
               return a_type(t, "typevar", {
                  typevar = (t.typevar:gsub("@.*", "")) .. "@" .. fresh_typevar_ctr,
                  is_pack = t.is_pack,
                  constraint = t.constraint and resolve(t.constraint, false),
               }), true
            end
         end
         return t, false
      end,
      ["typearg"] = function(typeargs, t, resolve)
         for _, ta in ipairs(typeargs) do
            if ta.typearg == t.typearg then
               return a_type(t, "typearg", {
                  typearg = (t.typearg:gsub("@.*", "")) .. "@" .. fresh_typevar_ctr,
                  is_pack = t.is_pack,
                  constraint = t.constraint and resolve(t.constraint, false),
               }), true
            end
         end
         return t, false
      end,
   }

   function types.fresh_typeargs(g)
      fresh_typevar_ctr = fresh_typevar_ctr + 1

      local newg, errs = types.map(g.typeargs, g, fresh_typevar_fns)
      if newg.typename == "invalid" then
         return newg, errs
      end

      assert(newg.typename == "generic", "Internal Compiler Error: error creating fresh type variables")
      assert(newg ~= g)
      newg.fresh = true

      return newg
   end
end







function types.untuple(t)
   local rt = t
   if rt.typename == "tuple" then
      rt = rt.tuple[1]
   end
   if rt == nil then
      return a_type(t, "nil", {})
   end
   return rt
end

function types.unite(w, typs, flatten_constants, implicit_nil)
   if #typs == 1 then
      return typs[1]
   end

   if implicit_nil == nil then
      implicit_nil = true
   end

   local ts = {}
   local stack = {}


   local types_seen = {}

   if implicit_nil then
      types_seen["nil"] = true
   end

   local i = 1
   while typs[i] or stack[1] do
      local t
      if stack[1] then
         t = table.remove(stack)
      else
         t = typs[i]
         i = i + 1
      end
      t = types.untuple(t)
      if t.typename == "union" then
         for _, s in ipairs(t.types) do
            table.insert(stack, s)
         end
      else
         local is_literal =
         (t.typename == "string" and t.literal) or
         (t.typename == "number" and t.literal ~= nil) or
         (t.typename == "integer" and t.literal ~= nil) or
         (t.typename == "boolean" and t.literal ~= nil)

         if types.lua_primitives[t.typename] and (flatten_constants or not is_literal) then
            if flatten_constants and is_literal then
               t = types.drop_constant_value(t)
            end
            if not types_seen[t.typename] then
               types_seen[t.typename] = true
               table.insert(ts, t)
            end
         else
            local typeid = t.typeid
            if t.typename == "nominal" and t.found then
               typeid = t.found.typeid
            end
            if not types_seen[typeid] then
               types_seen[typeid] = true
               table.insert(ts, t)
            end
         end
      end
   end

   if types_seen["invalid"] then
      return a_type(w, "invalid", {})
   end

   if #ts == 1 then
      return ts[1]
   else
      return a_type(w, "union", { types = ts })
   end
end

function types.resolve_for_special_function(t)
   if t.typename == "poly" then
      t = t.types[1]
   end
   if t.typename == "generic" then
      t = t.t
   end
   if t.typename == "function" then
      return t
   end
end

function types.drop_constant_value(t)
   if t.typename == "string" and t.literal then
      local ret = shallow_copy_new_type(t)
      ret.literal = nil
      return ret
   elseif t.typename == "number" and t.literal ~= nil then
      local ret = shallow_copy_new_type(t)
      ret.literal = nil
      return ret
   elseif t.typename == "integer" and t.literal ~= nil then
      local ret = shallow_copy_new_type(t)
      ret.literal = nil
      return ret
   elseif t.typename == "boolean" and t.literal ~= nil then
      local ret = shallow_copy_new_type(t)
      ret.literal = nil
      return ret
   elseif t.needs_compat then
      local ret = shallow_copy_new_type(t)
      ret.needs_compat = nil
      return ret
   end
   return t
end


function types.merge_results(w, previous, got, implicit_nil)
   if not previous then return types.drop_constant_values(got, false) end
   local result = a_type(w, "tuple", { tuple = {}, is_va = previous.is_va or got.is_va })
   local na, nb = #previous.tuple, #got.tuple
   for i = 1, math.max(na, nb) do
      local a = previous.tuple[i] or (previous.is_va and previous.tuple[na]) or a_type(w, "nil", {})
      local b = got.tuple[i] or (got.is_va and got.tuple[nb]) or a_type(w, "nil", {})
      result.tuple[i] = types.unite(w, { a, b }, true, implicit_nil)
   end
   return result
end

function types.drop_constant_values(t, keep_typedecls)
   if no_nested_types[t.typename] or (t.typename == "nominal" and not t.typevals) then
      return types.drop_constant_value(t)
   end

   local function has_constant(typ, seen, in_typedecl)
      if seen[typ] then
         return false
      end
      seen[typ] = true

      if typ.typename == "string" and typ.literal then
         if not (keep_typedecls and in_typedecl) then
            return true
         end
      elseif typ.typename == "number" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            return true
         end
      elseif typ.typename == "integer" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            return true
         end
      elseif typ.typename == "boolean" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            return true
         end
      elseif typ.needs_compat then
         return true
      end

      if no_nested_types[typ.typename] or (typ.typename == "nominal" and not typ.typevals) then
         return false
      end

      if typ.typename == "generic" then
         for _, tf in ipairs(typ.typeargs) do
            if has_constant(tf, seen, in_typedecl) then
               return true
            end
         end
         return has_constant(typ.t, seen, in_typedecl)
      elseif typ.typename == "array" then
         return has_constant(typ.elements, seen, in_typedecl)
      elseif typ.typename == "typearg" then
         if typ.constraint then
            return has_constant(typ.constraint, seen, in_typedecl)
         end
      elseif typ.typename == "typevar" then
         if typ.constraint then
            return has_constant(typ.constraint, seen, in_typedecl)
         end
      elseif typ.typename == "typedecl" then
         return has_constant(typ.def, seen, true)
      elseif typ.typename == "nominal" then
         if typ.typevals then
            for _, tf in ipairs(typ.typevals) do
               if has_constant(tf, seen, in_typedecl) then
                  return true
               end
            end
         end
      elseif typ.typename == "pack_expansion" then
         return has_constant(typ.pattern, seen, in_typedecl)
      elseif typ.typename == "function" then
         return has_constant(typ.args, seen, in_typedecl) or has_constant(typ.rets, seen, in_typedecl) or
         (typ.yields and has_constant(typ.yields, seen, in_typedecl))
      elseif typ.fields then
         local record_in_typedecl = in_typedecl or (keep_typedecls and typ.declname ~= nil)
         if typ.elements and has_constant(typ.elements, seen, record_in_typedecl) then
            return true
         end
         if typ.interface_list then
            for _, v in ipairs(typ.interface_list) do
               if has_constant(v, seen, record_in_typedecl) then
                  return true
               end
            end
         end
         for _, k in ipairs(typ.field_order) do
            if has_constant(typ.fields[k], seen, record_in_typedecl) then
               return true
            end
         end
         if typ.meta_fields then
            for _, k in ipairs(typ.meta_field_order) do
               if has_constant(typ.meta_fields[k], seen, record_in_typedecl) then
                  return true
               end
            end
         end
      elseif typ.typename == "map" then
         return has_constant(typ.keys, seen, in_typedecl) or has_constant(typ.values, seen, in_typedecl)
      elseif typ.typename == "union" then
         for _, tf in ipairs(typ.types) do
            if has_constant(tf, seen, in_typedecl) then
               return true
            end
         end
      elseif typ.typename == "poly" then
         for _, tf in ipairs(typ.types) do
            if has_constant(tf, seen, in_typedecl) then
               return true
            end
         end
      elseif typ.typename == "tupletable" then
         for _, tf in ipairs(typ.types) do
            if has_constant(tf, seen, in_typedecl) then
               return true
            end
         end
      elseif typ.typename == "tuple" then
         for _, tf in ipairs(typ.tuple) do
            if has_constant(tf, seen, in_typedecl) then
               return true
            end
         end
      elseif typ.typename == "self" then
         if typ.display_type ~= nil then
            return has_constant(typ.display_type, seen, in_typedecl)
         end
      end

      return false
   end

   if not has_constant(t, {}, false) then
      return t
   end

   local seen = {}

   local function drop(typ, in_typedecl)
      if seen[typ] then
         return seen[typ]
      end

      if typ.typename == "string" and typ.literal then
         if not (keep_typedecls and in_typedecl) then
            local ret = shallow_copy_new_type(typ)
            ret.literal = nil
            return ret
         end
      elseif typ.typename == "number" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            local ret = shallow_copy_new_type(typ)
            ret.literal = nil
            return ret
         end
      elseif typ.typename == "integer" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            local ret = shallow_copy_new_type(typ)
            ret.literal = nil
            return ret
         end
      elseif typ.typename == "boolean" and typ.literal ~= nil then
         if not (keep_typedecls and in_typedecl) then
            local ret = shallow_copy_new_type(typ)
            ret.literal = nil
            return ret
         end
      end
      if typ.needs_compat then
         local ret = shallow_copy_new_type(typ)
         ret.needs_compat = nil
         return ret
      end

      if no_nested_types[typ.typename] or (typ.typename == "nominal" and not typ.typevals) then
         return typ
      end

      local copy = shallow_copy_new_type(typ)
      seen[typ] = copy

      if typ.typename == "generic" then
         assert(copy.typename == "generic")
         copy.typeargs = {}
         for i, tf in ipairs(typ.typeargs) do
            copy.typeargs[i] = drop(tf, in_typedecl)
         end
         copy.t = drop(typ.t, in_typedecl)
      elseif typ.typename == "array" then
         assert(copy.typename == "array")
         copy.elements = drop(typ.elements, in_typedecl)
      elseif typ.typename == "typearg" then
         assert(copy.typename == "typearg")
         copy.typearg = typ.typearg
         copy.is_pack = typ.is_pack
         if typ.constraint then
            copy.constraint = drop(typ.constraint, in_typedecl)
         end
      elseif typ.typename == "unresolvable_typearg" then
         assert(copy.typename == "unresolvable_typearg")
         copy.typearg = typ.typearg
      elseif typ.typename == "unresolved_emptytable_value" then
         assert(copy.typename == "unresolved_emptytable_value")
         copy.emptytable_type = typ.emptytable_type
      elseif typ.typename == "typevar" then
         assert(copy.typename == "typevar")
         copy.typevar = typ.typevar
         copy.is_pack = typ.is_pack
         if typ.constraint then
            copy.constraint = drop(typ.constraint, in_typedecl)
         end
      elseif typ.typename == "typedecl" then
         assert(copy.typename == "typedecl")
         copy.def = drop(typ.def, true)
         copy.is_alias = typ.is_alias
         copy.is_nested_alias = typ.is_nested_alias
      elseif typ.typename == "nominal" then
         assert(copy.typename == "nominal")
         copy.names = typ.names
         if typ.typevals then
            copy.typevals = {}
            for i, tf in ipairs(typ.typevals) do
               copy.typevals[i] = drop(tf, in_typedecl)
            end
         end
         copy.found = typ.found
      elseif typ.typename == "pack_expansion" then
         assert(copy.typename == "pack_expansion")
         copy.pattern = drop(typ.pattern, in_typedecl)
         copy.parameter = typ.parameter
         copy.variadic = typ.variadic
      elseif typ.typename == "function" then
         assert(copy.typename == "function")
         copy.macroexp = typ.macroexp
         copy.min_arity = typ.min_arity
         copy.opt_args = typ.opt_args
         copy.is_method = typ.is_method
         copy.is_record_function = typ.is_record_function
         copy.args = drop(typ.args, in_typedecl)
         copy.rets = drop(typ.rets, in_typedecl)
         if typ.yields then copy.yields = drop(typ.yields, in_typedecl) end
         copy.special_function_handler = typ.special_function_handler
      elseif typ.fields then
         assert(copy.typename == "record" or copy.typename == "interface")
         copy.declname = typ.declname
         local record_in_typedecl = in_typedecl or (keep_typedecls and typ.declname ~= nil)
         if typ.elements then
            copy.elements = drop(typ.elements, record_in_typedecl)
         end
         if typ.interface_list then
            copy.interface_list = {}
            for i, v in ipairs(typ.interface_list) do
               copy.interface_list[i] = drop(v, record_in_typedecl)
            end
         end
         copy.is_userdata = typ.is_userdata
         copy.fields = {}
         copy.field_order = {}
         for i, k in ipairs(typ.field_order) do
            copy.field_order[i] = k
            copy.fields[k] = drop(typ.fields[k], record_in_typedecl)
         end
         if typ.meta_fields then
            copy.meta_fields = {}
            copy.meta_field_order = {}
            for i, k in ipairs(typ.meta_field_order) do
               copy.meta_field_order[i] = k
               copy.meta_fields[k] = drop(typ.meta_fields[k], record_in_typedecl)
            end
         end
      elseif typ.typename == "map" then
         assert(copy.typename == "map")
         copy.keys = drop(typ.keys, in_typedecl)
         copy.values = drop(typ.values, in_typedecl)
      elseif typ.typename == "union" then
         local out_types = {}
         for _, tf in ipairs(typ.types) do
            table.insert(out_types, drop(tf, in_typedecl))
         end
         local u = types.unite(typ, out_types, true, false)
         seen[typ] = u
         return u
      elseif typ.typename == "poly" then
         assert(copy.typename == "poly")
         copy.types = {}
         for i, tf in ipairs(typ.types) do
            copy.types[i] = drop(tf, in_typedecl)
         end
      elseif typ.typename == "tupletable" then
         assert(copy.typename == "tupletable")
         copy.inferred_at = typ.inferred_at
         copy.types = {}
         for i, tf in ipairs(typ.types) do
            copy.types[i] = drop(tf, in_typedecl)
         end
      elseif typ.typename == "tuple" then
         assert(copy.typename == "tuple")
         copy.is_va = typ.is_va
         copy.has_pack = typ.has_pack
         copy.tuple = {}
         for i, tf in ipairs(typ.tuple) do
            copy.tuple[i] = drop(tf, in_typedecl)
         end
      elseif typ.typename == "self" then
         assert(copy.typename == "self")
         if typ.display_type ~= nil then
            copy.display_type = drop(typ.display_type, in_typedecl)
         end
      end

      return copy
   end

   return drop(t, false)
end

function types.type_at(w, t)
   t.x = w.x
   t.y = w.y
   return t
end

function types.wrap_generic_if_typeargs(typeargs, t)
   if not typeargs then
      return t
   end

   assert(not (t.typename == "typedecl"))

   local gt = a_type(t, "generic", { t = t })
   gt.typeargs = typeargs
   return gt
end

function types.show_arity(f)
   local nfargs = #f.args.tuple
   if f.args.has_pack then
      return f.min_arity > 0 and "at least " .. f.min_arity or "any number"
   end
   if f.min_arity < nfargs then
      if f.min_arity > 0 then
         return "at least " .. f.min_arity .. (f.args.is_va and "" or " and at most " .. nfargs)
      else
         return (f.args.is_va and "any number" or "at most " .. nfargs)
      end
   else
      return tostring(nfargs or 0)
   end
end

function types.typedecl_to_nominal(w, name, t, resolved)
   local typevals
   local def = t.def
   if def.typename == "generic" then
      typevals = {}
      for _, a in ipairs(def.typeargs) do
         local parameter = a_type(a, "typevar", {
            typevar = a.typearg,
            constraint = a.constraint,
            is_pack = a.is_pack,
         })
         if a.is_pack then
            table.insert(typevals, a_type(a, "pack_expansion", {
               pattern = parameter, parameter = parameter,
            }))
         else
            table.insert(typevals, parameter)
         end
      end
   end
   local nom = a_type(w, "nominal", { names = { name } })
   nom.typevals = typevals
   nom.found = t
   nom.resolved = resolved
   return nom
end

local function ensure_not_method(t)
   if t.typename == "generic" then
      local tt = ensure_not_method(t.t)
      if tt ~= t.t then
         local gg = shallow_copy_new_type(t)
         gg.t = tt
         return gg
      end
   end

   if t.typename == "function" and t.is_method then
      t = shallow_copy_new_type(t);
      (t).is_method = false
   end
   return t
end

function types.internal_get_state()
   return fresh_typeid_ctr, fresh_typevar_ctr
end

function types.internal_force_state(typeid_ctr, typevar_ctr)
   fresh_typeid_ctr = typeid_ctr
   fresh_typevar_ctr = typevar_ctr
end

types.globals_typeid = new_typeid()
types.simple_types = simple_types
types.table_types = table_types
types.a_type = a_type
types.a_function = a_function
types.a_vararg = a_vararg
types.edit_type = edit_type
types.ensure_not_method = ensure_not_method
types.is_unknown = is_unknown
types.inferred_msg = inferred_msg
types.raw_type = raw_type
types.shallow_copy_new_type = shallow_copy_new_type
types.show_type = show_type
types.show_typevar = show_typevar
types.show_type_base = show_type_base

return types
