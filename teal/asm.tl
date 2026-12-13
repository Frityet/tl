--#pragma strict_nil off
-- Runtime for generated asm! calls. The assembler is only needed at compile time.
local ffi = require("ffi")
local jit = require("jit")
local record asm end

ffi.cdef[[
   void *mmap(void *, size_t, int, int, int, int64_t);
   int mprotect(void *, size_t, int);
   int munmap(void *, size_t);
   void sys_icache_invalidate(void *, size_t);
   void __clear_cache(void *, void *);
]]

local record Memory
   mmap: function(any, integer, integer, integer, integer, integer): ffi.CData
   munmap: function(ffi.CData, integer): integer
   mprotect: function(ffi.CData, integer, integer): integer
   sys_icache_invalidate: function(ffi.CData, integer)
   __clear_cache: function(ffi.CData, ffi.CData)
end
local libc = ffi.C as Memory
local abi = jit.os .. "/" .. jit.arch
local cache: {string:{integer:ffi.CData}} = {}
local count = 0

local function prepare(code: string, argc: integer): ffi.CData
   local bytes = code:gsub("%x%x", function(pair: string): string
      return string.char(tonumber(pair, 16) as integer)
   end)
   local size = #bytes
   local signature = "int (*)(" .. (argc == 0 and "void" or "int" .. (", int"):rep(argc - 1)) .. ")"
   local fn = ffi.typeof(signature)
   local anonymous = jit.os == "OSX" and 0x1000 or 0x20
   local mem = libc.mmap(nil, size, 3, anonymous + 2, -1, 0) -- RW, private
   if mem == ffi.cast("void *", -1) then error("asm!: mmap failed") end
   local function release()
      libc.munmap(mem, size)
   end
   local entry = ffi.gc(ffi.cast(fn, mem) as ffi.CData, release)
   ffi.copy(mem, bytes, size)
   if jit.arch == "arm64" then
      if jit.os == "OSX" then
         libc.sys_icache_invalidate(mem, size)
      else
         (ffi.load("libgcc_s.so.1") as Memory).__clear_cache(mem, (ffi.cast("char *", mem) as ffi.Array<integer>) + size)
      end
   end
   if libc.mprotect(mem, size, 5) ~= 0 then error("asm!: mprotect failed") end -- RX
   return entry
end

function asm.run(target: string, code: string, ...: integer): integer
   if target ~= abi then error("asm!: compiled for " .. target .. ", running on " .. abi) end
   local argc = select("#", ...)
   local entries = cache[code]
   if not entries then
      -- Bound executable mappings even in long-lived Lua states.
      if count == 128 then cache = {}; count = 0 end
      entries = {}
      cache[code] = entries
      count = count + 1
   end
   local entry = entries[argc]
   if not entry then
      entry = prepare(code, argc)
      entries[argc] = entry
   end
   return (entry as function(...: integer): integer)(...)
end

return asm
