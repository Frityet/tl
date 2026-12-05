--#pragma strict_nil on

local type Object = {any:any}

--- Build typed records with constructors, property hooks, and runtime validation.
local record Struct
   record Field
      name: string
      computed: boolean
      required: boolean
      readonly: boolean
      --- Calculate a default value for each new instance when the input is nil.
      default: (function(): any) | nil
      --- Read the instance and return the public field value.
      get: (function(any): any) | nil
      --- Receive the instance and new value. Write to the backing field.
      set: (function(any, any)) | nil
      --- Return true if the proposed instance satisfies this field invariant.
      invariant: (function(any): boolean) | nil
      message: string | nil
   end

   record Descriptor
      name: string
      fields: {Field}
      positional: {string}
      auto: boolean
      --- Return true if the instance with the proposed values is valid.
      invariant: (function(any): boolean) | nil
      by_name: {string:Field | nil}
      by_backing: {string:boolean}
      mt: {string:any}
   end
end

local type Field = Struct.Field
local type Descriptor = Struct.Descriptor

local function fail(desc: Descriptor, field: Field, message: string)
   error(desc.name .. "." .. field.name .. ": " .. message, 0)
end

local function backing(field: Field): string
   return "_" .. field.name
end

local function validate(desc: Descriptor, instance: any)
   if getmetatable(instance) ~= desc.mt then error(desc.name .. ": expected a struct instance", 0) end
   for _, field in ipairs(desc.fields) do
      if field.required and rawget(instance as Object, backing(field)) == nil then
         fail(desc, field, "a value is required")
      end
      local invariant = field.invariant
      if invariant and not invariant(instance) then fail(desc, field, field.message or "invariant failed") end
   end
   local invariant = desc.invariant
   if invariant and not invariant(instance) then error(desc.name .. ": struct invariant failed", 0) end
end

local function assign(field: Field, instance: any, value: any)
   local setter = field.set
   if setter then setter(instance, value)
   else rawset(instance as Object, backing(field), value) end
end

local function construct(desc: Descriptor, values: {string:any}): any
   for key in pairs(values) do
      local field = desc.by_name[key]
      if not field or field.computed then error(desc.name .. ": unknown constructor field '" .. key .. "'", 0) end
   end
   local out: {string:any} = {}
   for _, field in ipairs(desc.fields) do
      if not field.computed then
         local value = values[field.name]
         if value == nil then
            if field.required then fail(desc, field, "a value is required") end
            local default = assert(field.default, "struct default callback is missing")
            value = default()
         end
         out[backing(field)] = value
      end
   end
   -- Seed every backing field before a setter or invariant reads a sibling.
   local instance = setmetatable(out, desc.mt as metatable<{string:any}>)
   for _, field in ipairs(desc.fields) do
      local setter = field.set
      if setter then setter(instance, rawget(out, backing(field))) end
   end
   validate(desc, instance)
   return instance
end

--- Add constructors, property hooks, and validation to a generated record.
--- @param class_value Record that receives `:from`, `:validate`, and optional `:create`.
--- @param description Field definitions, constructor options, and optional record invariant.
function Struct.define(class_value: any, description: any)
   local class = class_value as {string:any}
   local desc = description as Descriptor
   desc.by_name = {}
   desc.by_backing = {}
   for _, field in ipairs(desc.fields) do
      desc.by_name[field.name] = field
      if not field.computed then desc.by_backing[backing(field)] = true end
   end
   desc.mt = {
      __index = function(self: Object, key: string): any
         local field = desc.by_name[key]
         if field then
            local getter = field.get
            if getter then return getter(self) end
            return rawget(self, backing(field))
         end
         if desc.by_backing[key] then return nil end
         return class[key]
      end,
      __newindex = function(self: any, key: string, value: any)
         -- A nil backing slot also needs raw write semantics.
         if desc.by_backing[key] then rawset(self as Object, key, value); return end
         local field = desc.by_name[key]
         if not field then return error(desc.name .. ": unknown property '" .. tostring(key) .. "'", 0) end
         if field.readonly then fail(desc, field, "property is readonly") end
         if field.required and value == nil then fail(desc, field, "a value is required") end
         -- Setters may change several raw fields. Restore all slots on failure.
         local previous: {string:any} = {}
         for name in pairs(desc.by_backing) do previous[name] = rawget(self as Object, name) end
         local ok, err = pcall(function()
            assign(field, self, value)
            validate(desc, self)
         end)
         if not ok then
            for name in pairs(desc.by_backing) do rawset(self as Object, name, previous[name]) end
            error(err, 0)
         end
      end,
   }
   class.from = function(_class: any, values: {string:any}): any return construct(desc, values) end
   class.validate = function(self: any): any validate(desc, self); return self end
   if desc.auto then
      class.create = function(_class: any, ...: any): any
         if select("#", ...) > #desc.positional then error(desc.name .. ": too many constructor arguments", 0) end
         local values: {string:any} = {}
         for i, name in ipairs(desc.positional) do values[name] = select(i, ...) end
         return construct(desc, values)
      end
   end
end

--- Declare a typed struct. Give each field a type and a default, or mark it
--- `property { required }`. Add hooks in the same property table.
---
--- ```teal
--- struct Counter {
---    constructor(auto);
---    value: integer = property {
---       default = 1;
---       invariant = x -> x._value > 0;
---       get = x -> x._value * 10;
---       set = |self, new| -> do self._value = new end;
---    };
--- }
--- local counter = Counter:create()
--- counter.value = 3
--- print(counter.value) -- 30
--- ```
---
--- Use `Name:from { ... }` to construct a value from a `Name.Init` record.
--- `constructor(auto)` also adds `Name:create(...)`. Pass required fields
--- first, then defaulted fields. Use declaration order within each group.
--- An omitted or nil argument uses the field default. Each instance gets
--- its own defaults. To write a custom constructor, omit `constructor(auto)`
--- and call `self:from { ... }` in the constructor.
---
--- All hooks receive the instance first. Inside a getter, read `self._value`
--- for the raw storage of `value`. A setter also receives the incoming value
--- and assigns to the backing field. Raw access bypasses hooks and validation.
--- Construction fills all raw slots before running setters in field order.
--- After setters run, field and whole-record invariants see the proposed
--- instance. Set `message` for a custom error or `readonly = true` to
--- prevent public writes after construction. A getter alone declares a
--- read-only computed property with no backing field or constructor input.
---
--- Use `invariant (x -> x.minimum <= x.maximum)` to check the whole record.
--- The check runs after construction and before a proposed field write.
--- Call `instance:validate()` to run the checks again. A write to a member
--- of a table field bypasses the property's hooks. Use checks without side
--- effects.
---
--- Use `implements(Interface, OtherInterface)` to declare interface
--- conformance. Define the methods after the struct. Use a bare struct name.
--- @param definition Struct name, field declarations, and optional headers.
--- @return Statements that declare and initialize the record.
macro Struct.(struct)!(definition: Expression): Operator<prefix, unary>
   local B = BLOCK_INDEXES
   local function node(kind, tk)
      local result = block(kind)
      result.tk = tk or ""
      return result
   end
   local function ident(name) return node("identifier", name) end
   local function str(value) return node("string", string.format("%q", value)) end
   local function boolean(value) return node("boolean", value and "true" or "false") end
   local used_names, visited = {}, {}
   local function collect_names(value)
      if visited[value] then return end
      visited[value] = true
      if value.tk then used_names[value.tk] = true end
      for key, child in pairs(value) do
         if type(key) == "number" and type(child) == "table" and child.kind then collect_names(child) end
      end
   end
   collect_names(definition)
   local function fresh(stem)
      local name, index = stem, 0
      while used_names[name] do index = index + 1; name = stem .. "_" .. index end
      used_names[name] = true
      return ident(name)
   end
   local function tuple(items)
      local out = node("tuple_type")
      out[1] = node("type_list")
      for _, item in ipairs(items) do table.insert(out[1], clone(item)) end
      return out
   end
   local function object(items)
      local out = node("literal_table")
      for _, item in ipairs(items) do
         local entry = node("literal_table_item", item[1])
         entry[B.LITERAL_TABLE_ITEM.KEY] = str(item[1])
         entry[B.LITERAL_TABLE_ITEM.VALUE] = clone(item[2])
         table.insert(out, entry)
      end
      return out
   end
   local function array(items)
      local out = node("literal_table")
      for i, value in ipairs(items) do
         local entry = node("literal_table_item")
         entry[B.LITERAL_TABLE_ITEM.KEY] = node("integer", tostring(i))
         entry[B.LITERAL_TABLE_ITEM.VALUE] = clone(value)
         table.insert(out, entry)
      end
      return out
   end
   local function name_value(value)
      if value.kind == "identifier" then return value.tk end
      if value.kind == "string" then
         local text = value.tk:match("^['\"]([%a_][%w_]*)['\"]$")
         if text then return text end
      end
      error("struct: expected an identifier or an identifier string", 0)
   end
   local function entries(value)
      assert(value and value.kind == "literal_table", "struct: expected a metadata table")
      local out = {}
      for _, item in ipairs(value) do
         local key = item[B.LITERAL_TABLE_ITEM.KEY]
         local option = item[B.LITERAL_TABLE_ITEM.VALUE]
         local name
         if key.kind == "integer" then
            assert(option.kind == "identifier" and option.tk == "required", "struct: expected the required marker")
            name = "required"
         else
            name = name_value(key)
            assert(name ~= "required", "struct: use property { required }")
         end
         assert(not out[name], "struct: duplicate metadata '" .. name .. "'")
         out[name] = item[B.LITERAL_TABLE_ITEM.VALUE]
      end
      return out
   end
   local function list(value)
      assert(value and value.kind == "literal_table", "struct: expected a list")
      local out = {}
      for _, item in ipairs(value) do
         assert(item[B.LITERAL_TABLE_ITEM.KEY].kind == "integer", "struct: expected a list")
         table.insert(out, item[B.LITERAL_TABLE_ITEM.VALUE])
      end
      return out
   end
   local function call(value)
      if value and value.kind == "op_funcall" then return value[B.OP.E1], value[B.OP.E2] end
      return nil, nil
   end
   local function nominal(value)
      local names = {}
      local function collect(part)
         if part.kind == "op_dot" then collect(part[B.OP.E1]); collect(part[B.OP.E2])
         else
            assert(part.kind == "identifier", "struct: expected an interface name")
            table.insert(names, part)
         end
      end
      collect(value)
      local out = node("nominal_type", names[1].tk)
      for _, part in ipairs(names) do table.insert(out, clone(part)) end
      return out, table.concat((function()
         local text = {}; for _, part in ipairs(names) do table.insert(text, part.tk) end; return text
      end)(), ".")
   end
   local function function_type(arguments, returns, optional)
      local out = node("function")
      local args = {}
      for i, typ in ipairs(arguments) do
         local argument = node("argument_type")
         argument[B.ARGUMENT_TYPE.TYPE] = clone(typ)
         if optional and optional[i] then argument[B.ARGUMENT_TYPE.OPTIONAL] = node("question", "?") end
         table.insert(args, argument)
      end
      out[B.FUNCTION_TYPE.ARGS] = tuple(args)
      out[B.FUNCTION_TYPE.RETS] = tuple(returns)
      return out
   end
   local function local_value(name, value, typ)
      local out = node("local_declaration")
      out[B.LOCAL_DECLARATION.VARS] = node("variable_list")
      out[B.LOCAL_DECLARATION.VARS][1] = clone(name)
      out[B.LOCAL_DECLARATION.EXPS] = node("expression_list")
      out[B.LOCAL_DECLARATION.EXPS][1] = clone(value)
      if typ then out[B.LOCAL_DECLARATION.DECL] = tuple({typ}) end
      return out
   end

   local name, arguments = call(definition)
   assert(name and arguments and #arguments == 1, "struct: expected Name { ... }")
   assert(name.kind == "identifier", "struct: generic parameters are deferred; expected a bare struct name")
   local schema = arguments[1]
   assert(schema.kind == "literal_table", "struct: expected a field table")
   local type_name = name.tk
   local self_type = nominal(name)
   local fields, by_name, interfaces = {}, {}, {}
   local auto = false
   local whole_invariant
   local header_seen = {}
   local reserved = {Init = true, from = true, validate = true}

   for _, item in ipairs(schema) do
      local typ = item[B.LITERAL_TABLE_ITEM.VALUE]
      local default = item[B.LITERAL_TABLE_ITEM.TYPED_VALUE]
      if default then
         local field_name = name_value(item[B.LITERAL_TABLE_ITEM.KEY])
         assert(not by_name[field_name], "struct: duplicate field '" .. field_name .. "'")
         local options, required, computed = {}, false, false
         local target, args = call(default)
         if target and target.kind == "identifier" and target.tk == "property" then
            assert(#args == 1, "struct: property expects one options table")
            options = entries(args[1])
            required = options.required ~= nil
            assert(not (required and options.default), "struct: required and default cannot be combined")
            computed = not required and not options.default and options.get ~= nil
            assert(required or options.default or computed, "struct: property needs a default, required, or a getter")
            if computed then
               assert(not options.set and (not options.readonly or options.readonly.tk == "true"),
                  "struct: a computed property is read-only")
            end
            default = options.default
         elseif (default.kind == "identifier" and default.tk == "required") or
               (target and target.kind == "identifier" and target.tk == "required") then
            error("struct: use property { required }", 0)
         end
         for key in pairs(options) do
            assert(key == "required" or key == "default" or key == "get" or key == "set" or key == "invariant" or key == "message" or key == "readonly",
               "struct: unknown property option '" .. key .. "'")
         end
         if options.readonly then assert(options.readonly.kind == "boolean", "struct: readonly must be a boolean literal") end
         if options.message then assert(options.message.kind == "string", "struct: message must be a string literal") end
         local field = {name = field_name, typ = typ, default = default, required = required, computed = computed, options = options}
         table.insert(fields, field); by_name[field_name] = field
      else
         assert(item[B.LITERAL_TABLE_ITEM.KEY].kind == "integer", "struct: fields require a type annotation and default")
         local target, args = call(typ)
         assert(target and target.kind == "identifier", "struct: expected implements(...), constructor(auto), or invariant(...)")
         local header = target.tk
         assert(not header_seen[header], "struct: duplicate header '" .. header .. "'")
         header_seen[header] = true
         if header == "implements" then
            local implemented = #args == 1 and args[1].kind == "literal_table" and list(args[1]) or args
            for _, interface in ipairs(implemented) do table.insert(interfaces, interface) end
         elseif header == "constructor" then
            assert(#args == 1 and args[1].kind == "identifier" and args[1].tk == "auto", "struct: constructor only accepts auto")
            auto = true; reserved.create = true
         elseif header == "invariant" then
            assert(#args == 1, "struct: invariant expects one callback")
            whole_invariant = args[1]
         else error("struct: unknown header '" .. header .. "'", 0) end
      end
   end

   for _, field in ipairs(fields) do
      assert(not reserved[field.name], "struct: reserved/generated member '" .. field.name .. "'")
      assert(field.computed or not by_name["_" .. field.name], "struct: backing field collision for '" .. field.name .. "'")
   end

   local out = block("statements")
   local declaration = (```local record $name end```)[1]
   local record_type = declaration[B.LOCAL_TYPE.VALUE][B.NEWTYPE.TYPEDECL][B.TYPEDECL.TYPE]
   local members = record_type[B.RECORD.FIELDS]
   local function add_member(container, member_name, typ)
      local member = node("record_field")
      member[B.RECORD_FIELD.NAME] = ident(member_name)
      member[B.RECORD_FIELD.TYPE] = clone(typ)
      table.insert(container, member)
   end
   local interface_list, seen_interfaces = node("interface_list"), {}
   for _, interface in ipairs(interfaces) do
      local typ, key = nominal(interface)
      if not seen_interfaces[key] then table.insert(interface_list, typ); seen_interfaces[key] = true end
   end
   if #interface_list > 0 then record_type[B.RECORD.INTERFACES] = interface_list end
   local init_name = ident("Init")
   local input = (```local record $init_name end```)[1]
   local input_members = input[B.LOCAL_TYPE.VALUE][B.NEWTYPE.TYPEDECL][B.TYPEDECL.TYPE][B.RECORD.FIELDS]
   for _, field in ipairs(fields) do
      add_member(members, field.name, field.typ)
      if not field.computed then
         add_member(members, "_" .. field.name, field.typ)
         local input_type = clone(field.typ)
         if not field.required then
            local union = node("union_type")
            union[1] = input_type; union[2] = nominal(ident("nil")); input_type = union
         end
         field.input_type = input_type
         add_member(input_members, field.name, input_type)
      end
   end
   table.insert(members, input)
   local input_type = nominal(`$name.Init`)
   add_member(members, "from", function_type({self_type, input_type}, {self_type}))
   add_member(members, "validate", function_type({self_type}, {self_type}))
   local positional, constructor_types, optional = {}, {self_type}, {}
   for _, required in ipairs({true, false}) do
      for _, field in ipairs(fields) do
         if not field.computed and field.required == required then
            table.insert(positional, str(field.name)); table.insert(constructor_types, field.input_type)
            optional[#constructor_types] = not field.required
         end
      end
   end
   if auto then add_member(members, "create", function_type(constructor_types, {self_type}, optional)) end
   table.insert(out, declaration)

   local setup = (```do end```)[1]
   local statements = setup[B.DO.BODY]
   local runtime = fresh("__struct_module")
   table.insert(statements, local_value(runtime, `require("auxlib.struct")`))
   local runtime_fields = {}
   for i, field in ipairs(fields) do
      local metadata = {{"name", str(field.name)}, {"required", boolean(field.required)},
         {"computed", boolean(field.computed)}, {"readonly", field.options.readonly or boolean(field.computed)}}
      if not field.required and not field.computed then
         local expression = field.default
         local callback = `|| -> $expression`
         local default_name = fresh("__struct_default_" .. i)
         table.insert(statements, local_value(default_name, callback, function_type({}, {field.typ})))
         table.insert(metadata, {"default", default_name})
      end
      for _, key in ipairs({"get", "invariant", "set"}) do
         local callback = field.options[key]
         if callback then
            assert(callback.kind == "function", "struct: " .. key .. " needs a function literal")
            local args, returns = {self_type}, {field.typ}
            if key == "invariant" then returns = {(nominal(ident("boolean")))} end
            if key == "set" then
               assert(#callback[B.FUNCTION.ARGS] == 2, "struct: set expects self and the new value")
               args, returns = {self_type, field.typ}, {}
            else
               assert(#callback[B.FUNCTION.ARGS] == 1, "struct: " .. key .. " expects self")
            end
            local callback_name = fresh("__struct_" .. key .. "_" .. i)
            table.insert(statements, local_value(callback_name, callback, function_type(args, returns)))
            table.insert(metadata, {key, callback_name})
         end
      end
      if field.options.message then table.insert(metadata, {"message", field.options.message}) end
      table.insert(runtime_fields, object(metadata))
   end
   local descriptor = {{"name", str(type_name)}, {"fields", array(runtime_fields)},
      {"positional", array(positional)}, {"auto", boolean(auto)}}
   if whole_invariant then
      assert(whole_invariant.kind == "function", "struct: invariant needs a function literal")
      local callback_name = fresh("__struct_invariant")
      table.insert(statements, local_value(callback_name, whole_invariant, function_type({self_type}, {(nominal(ident("boolean")))})))
      table.insert(descriptor, {"invariant", callback_name})
   end
   local description = object(descriptor)
   table.insert(statements, (`$runtime.define($name, $description)`))
   table.insert(out, setup)
   return out
end

return Struct
