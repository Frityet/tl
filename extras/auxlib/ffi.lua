

local ffi = require("ffi")




local Bindings = {}









local registered = {}
local next_namespace = 0





function Bindings.bind(namespace, definition, names)
   local failures = {}
   for _, name in ipairs(names) do
      local ok, library = pcall(ffi.load, name)
      if ok then
         local prefix = registered[definition]
         if not prefix then


            next_namespace = next_namespace + 1
            prefix = "tl_auxlib_ffi_" .. tostring(next_namespace) .. "_"
            ffi.cdef((definition:gsub("%$", prefix)))
            registered[definition] = prefix
         end
         local symbol_prefix = assert(prefix)
         local proxy = {
            __index = function(_, symbol)
               return library[symbol_prefix .. symbol]
            end,
            __newindex = function(_, symbol, value)
               library[symbol_prefix .. symbol] = value
            end,
         }
         setmetatable(namespace, proxy)
         return
      end
      table.insert(failures, name .. " (" .. tostring(library) .. ")")
   end
   error("ffi: could not load a library: " .. table.concat(failures, ", "), 2)
end





function Bindings.string(value, length)
   if length then return ffi.string(value, length) end
   return ffi.string(value)
end





































































































































































































































Bindings.new = ffi.new
Bindings.typeof = ffi.typeof
Bindings.sizeof = ffi.sizeof
Bindings.istype = ffi.istype

local next_struct = 0

function Bindings.bind_struct(class, fields, hooks)


   local declaration
   repeat
      next_struct = next_struct + 1
      declaration = "struct tl_auxlib_cstruct_" .. tostring(next_struct)
   until not pcall(ffi.typeof, declaration)
   ffi.cdef(declaration .. " {\n" .. fields .. "\n};")

   local methods = class


   local native_meta = {
      __index = function(value, key)
         local member = methods[key]
         if member ~= nil then return member end
         local index = methods.__index
         if index then return (index)(value, key) end
         error("unknown cstruct member " .. tostring(key), 2)
      end,
   }
   for _, name in ipairs(hooks) do
      if name == "__new" then
         native_meta.__new = function(ctype, ...)
            return (methods.__new)(class, ctype, ...)
         end
      elseif name ~= "__index" then
         local hook = name
         native_meta[hook] = function(...)
            return (methods[hook])(...)
         end
      end
   end
   local ctype = ffi.metatype(declaration, native_meta)
   methods.ctype = ctype
   setmetatable(methods, {
      __call = function(_, ...)
         return ctype(...)
      end,
   })
end































































































































































return Bindings
