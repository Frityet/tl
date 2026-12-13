
local ffi = require("ffi")
local jit = require("jit")

local backend = {}







local function fail(message)
   error("asm!: " .. message, 0)
end

local encoder
local directory

local function setup()
   if encoder then return end
   local path = package.searchpath("auxlib.dynasm.dynasm", package.path)
   if not path then return fail("build DynASM with make dynasm DYNASM_DIR=/path/to/LuaJIT/dynasm") end
   directory = assert(path:match("^(.*/)dynasm%.lua$"))
   ffi.cdef([[
      int tl_dasm_version(void);
      int tl_dasm_encode(const void *, const int *, int, unsigned char **, size_t *);
      void tl_dasm_free(void *);
   ]])
   encoder = ffi.load(directory .. "encoder.so")
end




local function preprocess(lines, locations)
   local output = {}
   local errors = {}
   local function writer(buffer)
      return { write = function(_, ...)
         table.insert(buffer, table.concat({ ... }))
         return true
      end, }
   end
   local index = 0
   local env = {
      arg = false, package = false,
      io = {
         stdout = writer(output), stderr = writer(errors),
         stdin = { lines = function()
            return function()
               index = index + 1
               return lines[index]
            end
         end, },
      },
      os = { exit = function()
         local diagnostic = table.concat(errors)
         local number, message = diagnostic:match(":(%d+): error: ([^\n]+)")
         local source = number and locations[tonumber(number)]
         fail((source and ("line " .. source .. ": ") or "") .. (message or "DynASM preprocessing failed"))
      end, },
   }
   env._G = env
   setmetatable(env, { __index = _G })
   env.require = function(name)
      if name == "bit" then return require(name) end
      if name ~= "dasm_x64" and name ~= "dasm_x86" and name ~= "dasm_arm64" then
         fail("unexpected DynASM module " .. name)
      end
      return assert(loadfile(directory .. name .. ".lua", "t", env))()
   end
   assert(loadfile(directory .. "dynasm.lua", "t", env))("-LN", "-")
   return table.concat(output)
end

function backend.encode(lines, locations)
   setup()
   local output = preprocess(lines, locations)
   if tonumber(output:match("DASM_VERSION != (%d+)")) ~= encoder.tl_dasm_version() then
      fail("DynASM version mismatch")
   end


   local length, data, calls = output:match("actions%[(%d+)%] = {([^}]+)};(.*)")
   if not data or not calls then return fail("missing DynASM action list") end
   local words = {}
   for word in data:gmatch("[^,%s]+") do
      table.insert(words, assert(tonumber(word)))
   end
   if #words ~= tonumber(length) then fail("invalid DynASM action list") end
   local actions = ffi.new(jit.arch == "x64" and "uint8_t[?]" or "uint32_t[?]", #words, words)
   local offsets = {}
   for line in calls:gmatch("[^\n]+") do
      local offset = tonumber(line:match("^dasm_put%(Dst, (%d+)%);$"))
      if not offset or offset >= #words then fail("expected static operands, use input(expression) for Teal values") end
      table.insert(offsets, offset)
   end
   if #offsets == 0 then fail("empty DynASM action list") end
   local positions = ffi.new("int[?]", #offsets, offsets)
   local code = ffi.new("unsigned char *[1]")
   local size = ffi.new("size_t[1]")
   local status = encoder.tl_dasm_encode(actions, positions, #offsets, code, size)
   local bytes = status == 0 and size[0] > 0 and ffi.string(code[0], tonumber(size[0])) or ""
   encoder.tl_dasm_free(code[0])
   if status ~= 0 then fail(("DynASM link failed (check local labels, status 0x%08x)"):format(status)) end
   if #bytes == 0 then fail("block generated no instructions") end
   return (bytes:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
end

return backend
