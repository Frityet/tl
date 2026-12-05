--#pragma strict_nil on

local ffi = require("ffi")

--- Declare typed bindings to C libraries through LuaJIT FFI.
--- The macro converts C types to Teal types. The module registers the C
--- declarations with LuaJIT when it loads the library.
local record Bindings
   type CType = ffi.CType
   type CData = ffi.CData
   type CInteger = integer | ffi.CInteger
   new: function<T is CData>(ffi.TypeSpec, ...: any): T
   typeof: function(ffi.TypeSpec, ...: any): ffi.CType
   sizeof: function(ffi.TypeSpec, ? integer): integer | nil
   istype: function(any, any): boolean
end

local registered: {string:string | nil} = {}
local next_namespace = 0

--- Load a library and attach its C symbols to a record.
--- @param namespace Record to receive the C symbols.
--- @param definition C declarations from the macro, with `$` marking private names.
--- @param names Library names to try in order.
function Bindings.bind<T>(namespace: T, definition: string, names: {string})
   local failures: {string} = {}
   for _, name in ipairs(names) do
      local ok, library = pcall(ffi.load, name)
      if ok then
         local prefix = registered[definition]
         if not prefix then
            -- LuaJIT shares declarations across libraries. Give each layout
            -- and signature its own lookup names.
            next_namespace = next_namespace + 1
            prefix = "tl_auxlib_ffi_" .. tostring(next_namespace) .. "_"
            ffi.cdef((definition:gsub("%$", prefix)))
            registered[definition] = prefix
         end
         local symbol_prefix = assert(prefix)
         local proxy: {string:any} = {
            __index = function(_: T, symbol: string): any
               return library[symbol_prefix .. symbol]
            end,
            __newindex = function(_: T, symbol: string, value: any)
               library[symbol_prefix .. symbol] = value
            end,
         }
         setmetatable(namespace, proxy as metatable<T>)
         return
      end
      table.insert(failures, name .. " (" .. tostring(library) .. ")")
   end
   error("ffi: could not load a library: " .. table.concat(failures, ", "), 2)
end

--- Copy a C character buffer into a Lua string.
--- @param value Pointer to readable characters.
--- @param length Number of bytes to copy. If nil, stop at the first NUL byte.
--- @return A Lua string with the copied bytes.
function Bindings.string(value: userdata, length?: integer): string
   if length then return ffi.string(value, length) end
   return ffi.string(value)
end

--- Define C structs and load a C library. Use one `CLib` record. List library
--- names in the order to try them. Use a nested `CStruct` record for each
--- C struct. Put C functions and exported variables in the outer record.
--- Use the field order and types from the C declarations. Give each function
--- a fixed parameter list.
---
--- ```teal
--- ffi!(
---    local record MyLib is CLib where lib == "mylib" or lib == "libmylib"
---       record SomeStruct is CStruct
---          a: int
---          str: ptr<const<char>>
---       end
---       my_func: function(int): SomeStruct
---    end
--- )
--- local result: MyLib.SomeStruct = MyLib.my_func(42)
--- print(result.a)
--- ```
---
--- Use `ptr<T>` for a pointer and `const<T>` for a const type. Use `CString`
--- for `ptr<const<char>>`. A pointer parameter accepts userdata or nil.
--- A CString parameter also accepts Lua strings. Pointer fields and return
--- values have type `userdata`.
--- @param declaration One local record marked `is CLib`.
--- @return A typed record with access to the C symbols.
macro Bindings.ffi!(declaration: Statement): Statement
   local B = BLOCK_INDEXES
   local R = B.RECORD
   local F = B.RECORD_FIELD

   if declaration.kind == "statements" then
      assert(#declaration == 1, "ffi: expected one local record")
      declaration = declaration[1]
   end
   local function unpack_record(statement, marker)
      assert(statement.kind == "local_type", "ffi: expected a record marked is " .. marker)
      local name = statement[B.LOCAL_TYPE.VAR]
      local value = statement[B.LOCAL_TYPE.VALUE]
      local def = value and value[B.NEWTYPE.TYPEDECL]
      local layout = def and def[B.TYPEDECL.TYPE]
      assert(layout and layout.kind == "record", "ffi: expected a record marked is " .. marker)
      local interfaces = layout[R.INTERFACES]
      assert(interfaces and #interfaces == 1 and
         interfaces[1][B.NOMINAL_TYPE.NAME].tk == marker and #interfaces[1] == 1,
         "ffi: expected " .. name.tk .. " to use is " .. marker)
      assert(not layout[R.ARRAY_TYPE] and not layout[R.META_FIELDS], "ffi: C records cannot have array or metamethod fields")
      layout[R.INTERFACES] = nil
      return name, layout
   end

   local name, library = unpack_record(declaration, "CLib")
   local where = assert(library[R.WHERE_CLAUSE], "ffi: expected where lib == \"library name\"")
   local names = `{}`
   local function add_names(condition)
      if condition.kind == "paren" then
         add_names(condition[B.PAREN.EXP])
         return
      end
      local left, right = condition[B.OP.E1], condition[B.OP.E2]
      if condition.kind == "op_or" then
         add_names(left)
         add_names(right)
         return
      end
      assert(condition.kind == "op_eq" and left.kind == "identifier" and left.tk == "lib" and right.kind == "string",
         "ffi: use where lib == \"name\", with or between fallback names")
      local item = (`{$right}`)[1]
      item[B.LITERAL_TABLE_ITEM.KEY].tk = tostring(#names + 1)
      table.insert(names, item)
   end
   add_names(where[B.MACROEXP.EXP])
   library[R.WHERE_CLAUSE] = nil

   local function c_identifier(node)
      assert(node.tk:match("^[A-Za-z_][A-Za-z_0-9]*$"), "ffi: invalid C name " .. node.tk)
      return node.tk
   end

   local structs, order, definitions = {}, {}, {}
   for _, field in ipairs(library[R.FIELDS]) do
      if field.kind == "local_type" then
         local key, layout = unpack_record(field, "CStruct")
         local struct = c_identifier(key)
         assert(not structs[struct], "ffi: duplicate C struct " .. struct)
         assert(not layout[R.WHERE_CLAUSE], "ffi: a CStruct cannot have a where clause")
         local tag = "struct $" .. struct
         structs[struct] = { layout = layout, tag = tag }
         table.insert(order, struct)
         table.insert(definitions, tag .. ";")
         table.insert(layout, block("userdata"))
      end
   end

   local scalars = {
      char = {"char", "integer"}, schar = {"signed char", "integer"}, uchar = {"unsigned char", "integer"},
      short = {"short", "integer"}, ushort = {"unsigned short", "integer"},
      int = {"int", "integer"}, uint = {"unsigned int", "integer"},
      long = {"long", "integer | userdata"}, ulong = {"unsigned long", "integer | userdata"},
      longlong = {"long long", "userdata"}, ulonglong = {"unsigned long long", "userdata"},
      int8_t = {"int8_t", "integer"}, uint8_t = {"uint8_t", "integer"},
      int16_t = {"int16_t", "integer"}, uint16_t = {"uint16_t", "integer"},
      int32_t = {"int32_t", "integer"}, uint32_t = {"uint32_t", "integer"},
      int64_t = {"int64_t", "userdata"}, uint64_t = {"uint64_t", "userdata"},
      size_t = {"size_t", "integer | userdata"}, ptrdiff_t = {"ptrdiff_t", "integer | userdata"},
      float = {"float", "number"}, double = {"double", "number"}, bool = {"_Bool", "boolean"},
   }
   local types = {
      integer = (`nil as integer`)[B.OP.E2],
      number = (`nil as number`)[B.OP.E2],
      boolean = (`nil as boolean`)[B.OP.E2],
      userdata = (`nil as userdata`)[B.OP.E2],
      ["integer | userdata"] = (`nil as integer | userdata`)[B.OP.E2],
      ["userdata | nil"] = (`nil as userdata | nil`)[B.OP.E2],
      ["string | userdata | nil"] = (`nil as string | userdata | nil`)[B.OP.E2],
   }
   local function type_node(text)
      return clone(types[text])
   end

   local function pointer_type(parameter, is_string)
      if not parameter then return type_node("userdata") end
      return type_node(is_string and "string | userdata | nil" or "userdata | nil")
   end

   -- Return the C spelling, Teal type and any struct needed by value.
   local function convert(typ, allow_void, parameter)
      assert(typ and typ.kind == "nominal_type", "ffi: expected a C type name")
      local key = typ[B.NOMINAL_TYPE.NAME].tk
      if key == "ptr" or key == "const" then
         local args = typ[2]
         assert(#typ == 2 and args.kind ~= "identifier" and #args == 1,
            "ffi: " .. key .. " expects one C type")
         local inner = args[1]
         local c, tl, dependency = convert(inner, key == "ptr" or allow_void, parameter)
         if key == "const" then return c .. " const", tl, dependency end
         return c .. " *", pointer_type(parameter, c == "char const")
      end
      assert(#typ == 1, "ffi: expected a bare C type name")
      if key == "void" then
         assert(allow_void, "ffi: void is only valid as a pointer target or return type")
         return "void"
      elseif key == "CString" then
         return "char const *", pointer_type(parameter, true)
      elseif scalars[key] then
         local tl = scalars[key][2]
         return scalars[key][1], type_node(parameter and tl == "userdata" and "integer | userdata" or tl)
      elseif structs[key] then
         return structs[key].tag, clone(typ), key
      end
      error("ffi: unknown C type " .. key)
   end

   local state = {}
   local function emit_struct(key)
      if state[key] == "done" then return end
      assert(not state[key], "ffi: cyclic by-value struct dependency at " .. key)
      state[key] = "visiting"
      local struct = structs[key]
      local result = {}
      local seen = {}
      for _, field in ipairs(struct.layout[R.FIELDS]) do
         if field.kind ~= "comment" then
            assert(field.kind == "record_field", "ffi: CStruct only accepts data fields")
            local member = c_identifier(field[F.NAME])
            assert(not seen[member], "ffi: duplicate struct field " .. member)
            seen[member] = true
            local c, tl, dependency = convert(field[F.TYPE])
            if dependency then emit_struct(dependency) end
            table.insert(result, "   " .. c .. " " .. member .. ";")
            field[F.TYPE] = tl
         end
      end
      assert(#result > 0, "ffi: CStruct " .. key .. " needs at least one field")
      table.insert(definitions, struct.tag .. " {\n" .. table.concat(result, "\n") .. "\n};")
      state[key] = "done"
   end
   for _, key in ipairs(order) do emit_struct(key) end

   local seen = {}
   for _, field in ipairs(library[R.FIELDS]) do
      if field.kind == "record_field" then
         local symbol = c_identifier(field[F.NAME])
         -- Resolve the actual exported name through an assembler label.
         local exported = ' __asm__("' .. symbol .. '");'
         assert(not seen[symbol] and not structs[symbol], "ffi: duplicate library member " .. symbol)
         seen[symbol] = true
         local typ = field[F.TYPE]
         if typ.kind == "function" then
            assert(not typ[B.FUNCTION_TYPE.MACROEXP], "ffi: C functions cannot have a macro expression")
            local args = typ[B.FUNCTION_TYPE.ARGS][1]
            local args_c = {}
            for _, arg in ipairs(args) do
               local A = B.ARGUMENT_TYPE
               assert(not arg[A.VARARG] and not arg[A.OPTIONAL], "ffi: C functions need fixed, required parameters")
               local c, tl = convert(arg[A.TYPE], false, true)
               arg[A.TYPE] = tl
               table.insert(args_c, c)
            end
            local result = typ[B.FUNCTION_TYPE.RETS][1]
            assert(#result <= 1, "ffi: C functions return at most one value")
            local c_result = "void"
            if result[1] then
               local c, tl = convert(result[1], true)
               c_result, result[1] = c, tl
            end
            table.insert(definitions, c_result .. " $" .. symbol .. "(" ..
               (#args_c == 0 and "void" or table.concat(args_c, ", ")) .. ")" .. exported)
         else
            local c, tl = convert(typ)
            field[F.TYPE] = tl
            table.insert(definitions, "extern " .. c .. " $" .. symbol .. exported)
         end
      else
         assert(field.kind == "local_type" or field.kind == "comment", "ffi: unsupported CLib member")
      end
   end
   assert(#definitions > 0, "ffi: no C declarations")

   local cdef = block("string")
   cdef.tk = string.format("%q", table.concat(definitions, "\n"))
   local out = block("statements")
   table.insert(out, declaration)
   table.insert(out, `require("auxlib.ffi").bind($name, $cdef, $names)`)
   return out
end

--- Allocate raw cdata. This is LuaJIT's ffi.new and bypasses a cstruct __new.
Bindings.new = ffi.new
Bindings.typeof = ffi.typeof
Bindings.sizeof = ffi.sizeof
Bindings.istype = ffi.istype

local next_struct = 0

function Bindings.bind_struct<T>(class: T, fields: string, hooks: {string})
   -- A private C tag gives each Teal declaration its own native type,
   -- including when two declarations have identical fields.
   local declaration: string
   repeat
      next_struct = next_struct + 1
      declaration = "struct tl_auxlib_cstruct_" .. tostring(next_struct)
   until not pcall(ffi.typeof, declaration)
   ffi.cdef(declaration .. " {\n" .. fields .. "\n};")

   local methods = class as {string:any}
   -- The metatable stays fixed. Forward to the record so methods can be
   -- defined after the declaration, including hooks registered here.
   local native_meta: {string:any} = {
      __index = function(value: ffi.CData, key: any): any
         local member = methods[key as string]
         if member ~= nil then return member end
         local index = methods.__index
         if index then return (index as function(ffi.CData, any): any)(value, key) end
         error("unknown cstruct member " .. tostring(key), 2)
      end,
   }
   for _, name in ipairs(hooks) do
      if name == "__new" then
         native_meta.__new = function(ctype: ffi.CType, ...: any): any
            return (methods.__new as function(T, ffi.CType, ...: any): any)(class, ctype, ...)
         end
      elseif name ~= "__index" then
         local hook = name
         native_meta[hook] = function(...: any): any
            return (methods[hook] as function(...: any): any)(...)
         end
      end
   end
   local ctype = ffi.metatype(declaration, native_meta)
   methods.ctype = ctype
   setmetatable(methods, {
      __call = function(_: {string:any}, ...: any): any
         return ctype(...)
      end,
   } as metatable<{string:any}>)
end

--- Define a non-generic record backed by native LuaJIT cdata.
--- By default, the record forwards its arguments to the LuaJIT ctype.
--- Use a named or positional native initializer. To expose a constructor
--- that chooses the allocation size for a flexible array, declare `__new`.
---
--- Declare `metamethod __new: function(ffi.CType, ...: any): self`
--- to provide a constructor. Implement it with a colon method and use
--- `ffi.new(ty, ...)` to allocate raw cdata inside it.
--- @param declaration One local record with a fixed C layout.
--- @return The typed record and its native LuaJIT metatype registration.
macro Bindings.cstruct!(declaration: Statement): Statement
   local B = BLOCK_INDEXES
   local R, F = B.RECORD, B.RECORD_FIELD
   local statement = declaration[1]
   assert(#declaration == 1 and statement.kind == "local_type", "cstruct: expected one local record")
   local name = statement[B.LOCAL_TYPE.VAR]
   local def = statement[B.LOCAL_TYPE.VALUE][B.NEWTYPE.TYPEDECL][B.TYPEDECL.TYPE]
   assert(def.kind == "record", "cstruct: expected a non-generic record")
   assert(not def[R.ARRAY_TYPE] and not def[R.WHERE_CLAUSE], "cstruct: the decorator defines the native layout and type test")

   local native = block("identifier")
   native.tk = "__auxlib_cstruct_ffi_" .. name.tk .. "_" .. tostring(name.y) .. "_" .. tostring(name.x)
   local boilerplate = ```
      local $native = require("ffi")
      local record $name is userdata, $native.CData
         where $native.istype($name.ctype, self)
         record Init end
         ctype: $native.CType
         metamethod __call: function(self, ...: any): self
      end
   ```
   local template = boilerplate[2][B.LOCAL_TYPE.VALUE][B.NEWTYPE.TYPEDECL][B.TYPEDECL.TYPE]
   local init_record = template[R.FIELDS][1][B.LOCAL_TYPE.VALUE][B.NEWTYPE.TYPEDECL][B.TYPEDECL.TYPE]
   local call_field = template[R.META_FIELDS][1]
   local call_args = call_field[F.TYPE][B.FUNCTION_TYPE.ARGS][1]
   local fields = def[R.FIELDS]
   local c_fields, hooks = {}, {}
   local seen = {Init = true, ctype = true}
   local flexible = false

   local cdata = (`nil as $native.CData`)[B.OP.E2]
   local types = {
      integer = (`nil as integer`)[B.OP.E2],
      number = (`nil as number`)[B.OP.E2],
      boolean = (`nil as boolean`)[B.OP.E2],
      wide_integer = (`nil as $native.CInteger`)[B.OP.E2],
   }
   local scalars = {
      integer = {"int32_t", "integer"}, number = {"double", "number"}, boolean = {"bool", "boolean"},
      char = {"char", "integer"}, schar = {"signed char", "integer"}, uchar = {"unsigned char", "integer"},
      short = {"short", "integer"}, ushort = {"unsigned short", "integer"},
      int = {"int", "integer"}, uint = {"unsigned int", "integer"},
      long = {"long", "wide_integer"}, ulong = {"unsigned long", "wide_integer"},
      longlong = {"long long", "wide_integer"}, ulonglong = {"unsigned long long", "wide_integer"},
      int8_t = {"int8_t", "integer"}, uint8_t = {"uint8_t", "integer"},
      int16_t = {"int16_t", "integer"}, uint16_t = {"uint16_t", "integer"},
      int32_t = {"int32_t", "integer"}, uint32_t = {"uint32_t", "integer"},
      int64_t = {"int64_t", "wide_integer"}, uint64_t = {"uint64_t", "wide_integer"},
      size_t = {"size_t", "wide_integer"}, ptrdiff_t = {"ptrdiff_t", "wide_integer"},
      float = {"float", "number"}, double = {"double", "number"}, bool = {"bool", "boolean"},
   }
   local function convert(typ, as_pointee)
      assert(typ and typ.kind == "nominal_type", "cstruct: expected a C field type")
      local tail = typ[#typ]
      local args = tail.kind == "type_list" and tail
      local kind = (args and typ[#typ - 1] or tail).tk
      if kind == "ptr" or kind == "FlexibleArrayMember" or kind == "const" then
         assert(args and #args == 1, "cstruct: " .. kind .. " expects one C type")
         assert(kind ~= "const" or as_pointee, "cstruct: const is supported on pointer targets")
         assert(kind ~= "FlexibleArrayMember" or not as_pointee, "cstruct: expected a fixed-size element type")
         local c, tl, array = convert(args[1], kind ~= "FlexibleArrayMember")
         assert(not array, "cstruct: a flexible array must be a trailing field")
         if kind == "const" then return c .. " const", tl end
         local view = tl and (`nil as $native.Array<$tl>`)[B.OP.E2] or cdata
         if kind == "ptr" then return c .. " *", view, nil, (`nil as $view | nil`)[B.OP.E2] end
         return c, view, "[?]", (`nil as {$tl} | nil`)[B.OP.E2]
      end
      assert(#typ == 1, "cstruct: expected a bare C scalar type")
      if as_pointee and kind == "void" then return "void" end
      local scalar = assert(scalars[kind], "cstruct: unsupported C field type " .. kind)
      local read = types[scalar[2]]
      local write = scalar[2] == "wide_integer" and (`nil as integer | $read`)[B.OP.E2] or read
      return scalar[1], read, nil, write
   end

   for _, field in ipairs(fields) do
      if field.kind ~= "comment" then
         assert(field.kind == "record_field", "cstruct: expected a data field or metamethod")
         assert(not flexible, "cstruct: a flexible array must be the last field")
         local member = field[F.NAME].tk
         assert(member:match("^[A-Za-z_][A-Za-z_0-9]*$"), "cstruct: invalid C field name " .. member)
         assert(not seen[member], "cstruct: duplicate or reserved field " .. member)
         seen[member] = true
         local c, read, suffix, write = convert(field[F.TYPE], false)
         local input = clone(field)
         input[F.TYPE] = clone(write or read)
         field[F.TYPE] = clone(read)
         table.insert(init_record[R.FIELDS], input)
         table.insert(c_fields, "   " .. c .. " " .. member .. (suffix or "") .. ";")
         flexible = suffix ~= nil
      end
   end
   assert(#c_fields > 0, "cstruct: expected at least one data field")

   local new, meta_fields = nil, block("record_body")
   for _, field in ipairs(def[R.META_FIELDS] or {}) do
      if field.kind == "comment" then
         table.insert(meta_fields, field)
      else
         local hook = field[F.NAME].tk
         assert(hook ~= "__call" and hook ~= "__is" and not seen[hook], "cstruct: duplicate or reserved hook " .. hook)
         seen[hook] = true
         local signature = field[F.TYPE]
         assert(signature.kind == "function" and not signature[B.FUNCTION_TYPE.MACROEXP], "cstruct: expected a function type for " .. hook)
         local method = clone(field)
         if hook == "__new" then
            local args = signature[B.FUNCTION_TYPE.ARGS][1]
            local first = args[1]
            local ctype = first and first[B.ARGUMENT_TYPE.TYPE]
            assert(ctype and ctype.kind == "nominal_type" and ctype[#ctype].tk == "CType",
               "cstruct: __new takes ffi.CType as its first parameter")
            local method_args = method[F.TYPE][B.FUNCTION_TYPE.ARGS][1]
            local receiver = clone(call_args[1])
            local receiver_name = block("identifier")
            receiver_name.tk = "self"
            receiver[B.ARGUMENT_TYPE.NAME] = receiver_name
            table.insert(method_args, 1, receiver)
            new = clone(signature)
            new[B.FUNCTION_TYPE.ARGS][1][1] = clone(call_args[1])
         else
            table.insert(meta_fields, field)
         end
         table.insert(fields, method)
         table.insert(hooks, hook)
      end
   end
   if new then
      call_field[F.TYPE] = new
   end
   table.insert(meta_fields, call_field)
   def[R.META_FIELDS] = meta_fields
   def[R.WHERE_CLAUSE] = template[R.WHERE_CLAUSE]
   local interfaces = def[R.INTERFACES] or block("interface_list")
   for _, iface in ipairs(template[R.INTERFACES]) do table.insert(interfaces, iface) end
   def[R.INTERFACES] = interfaces
   table.insert(def, block("userdata"))
   for _, field in ipairs(template[R.FIELDS]) do table.insert(fields, field) end

   local cdef = block("string")
   cdef.tk = string.format("%q", table.concat(c_fields, "\n"))
   local native_hooks = to_block(hooks)
   local out = block("statements")
   table.insert(out, boilerplate[1])
   table.insert(out, statement)
   table.insert(out, `require("auxlib.ffi").bind_struct($name, $cdef, $native_hooks)`)
   return out
end

return Bindings
