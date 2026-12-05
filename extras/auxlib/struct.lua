




local Struct = { Field = {}, Descriptor = {} }
































local function fail(desc, field, message)
   error(desc.name .. "." .. field.name .. ": " .. message, 0)
end

local function backing(field)
   return "_" .. field.name
end

local function validate(desc, instance)
   if getmetatable(instance) ~= desc.mt then error(desc.name .. ": expected a struct instance", 0) end
   for _, field in ipairs(desc.fields) do
      if field.required and rawget(instance, backing(field)) == nil then
         fail(desc, field, "a value is required")
      end
      local invariant = field.invariant
      if invariant and not invariant(instance) then fail(desc, field, field.message or "invariant failed") end
   end
   local invariant = desc.invariant
   if invariant and not invariant(instance) then error(desc.name .. ": struct invariant failed", 0) end
end

local function assign(field, instance, value)
   local setter = field.set
   if setter then setter(instance, value)
   else rawset(instance, backing(field), value) end
end

local function construct(desc, values)
   for key in pairs(values) do
      local field = desc.by_name[key]
      if not field or field.computed then error(desc.name .. ": unknown constructor field '" .. key .. "'", 0) end
   end
   local out = {}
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

   local instance = setmetatable(out, desc.mt)
   for _, field in ipairs(desc.fields) do
      local setter = field.set
      if setter then setter(instance, rawget(out, backing(field))) end
   end
   validate(desc, instance)
   return instance
end




function Struct.define(class_value, description)
   local class = class_value
   local desc = description
   desc.by_name = {}
   desc.by_backing = {}
   for _, field in ipairs(desc.fields) do
      desc.by_name[field.name] = field
      if not field.computed then desc.by_backing[backing(field)] = true end
   end
   desc.mt = {
      __index = function(self, key)
         local field = desc.by_name[key]
         if field then
            local getter = field.get
            if getter then return getter(self) end
            return rawget(self, backing(field))
         end
         if desc.by_backing[key] then return nil end
         return class[key]
      end,
      __newindex = function(self, key, value)

         if desc.by_backing[key] then rawset(self, key, value); return end
         local field = desc.by_name[key]
         if not field then return error(desc.name .. ": unknown property '" .. tostring(key) .. "'", 0) end
         if field.readonly then fail(desc, field, "property is readonly") end
         if field.required and value == nil then fail(desc, field, "a value is required") end

         local previous = {}
         for name in pairs(desc.by_backing) do previous[name] = rawget(self, name) end
         local ok, err = pcall(function()
            assign(field, self, value)
            validate(desc, self)
         end)
         if not ok then
            for name in pairs(desc.by_backing) do rawset(self, name, previous[name]) end
            error(err, 0)
         end
      end,
   }
   class.from = function(_class, values) return construct(desc, values) end
   class.validate = function(self) validate(desc, self); return self end
   if desc.auto then
      class.create = function(_class, ...)
         if select("#", ...) > #desc.positional then error(desc.name .. ": too many constructor arguments", 0) end
         local values = {}
         for i, name in ipairs(desc.positional) do values[name] = select(i, ...) end
         return construct(desc, values)
      end
   end
end























































































































































































































































































































































return Struct
