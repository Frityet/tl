--#pragma strict_nil on
local ffi = require("ffi")
local jit = require("jit")

local record backend end

local record Encoder
   tl_dasm_version: function(): integer
   tl_dasm_encode: function(ffi.CData, ffi.CData, integer, ffi.CData, ffi.CData): integer
   tl_dasm_free: function(ffi.CData)
end

local function fail(message: string)
   error("asm!: " .. message, 0)
end

local encoder: Encoder
local directory: string

local function setup()
   if encoder then return end
   local path = package.searchpath("auxlib.dynasm.dynasm", package.path)
   if not path then return fail("build DynASM with make dynasm DYNASM_DIR=/path/to/LuaJIT/dynasm") end
   directory = assert(path:match("^(.*/)dynasm%.lua$"))
   ffi.cdef[[
      int tl_dasm_version(void);
      int tl_dasm_encode(const void *, const int *, int, unsigned char **, size_t *);
      void tl_dasm_free(void *);
   ]]
   encoder = ffi.load(directory .. "encoder.so") as Encoder
end

-- DynASM is a command-line Lua program with per-translation module state.
-- Give each block fresh modules and in-memory streams. Never run a shell,
-- compile user C, or let the preprocessor terminate the Teal process.
local function preprocess(lines: {string}, locations: {integer}): string
   local output: {string} = {}
   local errors: {string} = {}
   local function writer(buffer: {string}): {string:function}
      return { write = function(_: any, ...: string): boolean
         table.insert(buffer, table.concat({...}))
         return true
      end }
   end
   local index = 0
   local env: {string:any} = {
      arg = false, package = false,
      io = {
         stdout = writer(output), stderr = writer(errors),
         stdin = { lines = function(): function
            return function(): string
               index = index + 1
               return lines[index]
            end
         end },
      },
      os = { exit = function()
         local diagnostic = table.concat(errors)
         local number, message = diagnostic:match(":(%d+): error: ([^\n]+)")
         local source = number and locations[tonumber(number) as integer]
         fail((source and ("line " .. source .. ": ") or "") .. (message or "DynASM preprocessing failed"))
      end },
   }
   env._G = env
   setmetatable(env, { __index = _G } as metatable<{string:any}>)
   env.require = function(name: string): any
      if name == "bit" then return require(name) end
      if name ~= "dasm_x64" and name ~= "dasm_x86" and name ~= "dasm_arm64" then
         fail("unexpected DynASM module " .. name)
      end
      return assert(loadfile(directory .. name .. ".lua", "t", env))()
   end
   assert(loadfile(directory .. "dynasm.lua", "t", env))("-LN", "-")
   return table.concat(output)
end

function backend.encode(lines: {string}, locations: {integer}): string
   setup()
   local output = preprocess(lines, locations)
   if tonumber(output:match("DASM_VERSION != (%d+)")) ~= encoder.tl_dasm_version() then
      fail("DynASM version mismatch")
   end
   -- Consume only the static action array and argument-free dasm_put calls.
   -- A nonconstant immediate would otherwise become a C vararg expression.
   local length, data, calls = output:match("actions%[(%d+)%] = {([^}]+)};(.*)")
   if not data or not calls then return fail("missing DynASM action list") end
   local words: {integer} = {}
   for word in data:gmatch("[^,%s]+") do
      table.insert(words, assert(tonumber(word) as integer))
   end
   if #words ~= tonumber(length) then fail("invalid DynASM action list") end
   local actions: ffi.CData = ffi.new(jit.arch == "x64" and "uint8_t[?]" or "uint32_t[?]", #words, words)
   local offsets: {integer} = {}
   for line in calls:gmatch("[^\n]+") do
      local offset = tonumber(line:match("^dasm_put%(Dst, (%d+)%);$")) as integer
      if not offset or offset >= #words then fail("expected static operands, use input(expression) for Teal values") end
      table.insert(offsets, offset)
   end
   if #offsets == 0 then fail("empty DynASM action list") end
   local positions: ffi.CData = ffi.new("int[?]", #offsets, offsets)
   local code: ffi.Array<ffi.CData> = ffi.new("unsigned char *[1]")
   local size: ffi.Array<integer> = ffi.new("size_t[1]")
   local status = encoder.tl_dasm_encode(actions, positions, #offsets, code, size)
   local bytes = status == 0 and size[0] > 0 and ffi.string(code[0], tonumber(size[0]) as integer) or ""
   encoder.tl_dasm_free(code[0])
   if status ~= 0 then fail(("DynASM link failed (check local labels, status 0x%08x)"):format(status)) end
   if #bytes == 0 then fail("block generated no instructions") end
   return (bytes:gsub(".", function(c: string): string return ("%02x"):format(c:byte() as integer) end))
end

return backend
