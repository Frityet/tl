local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local string = _tl_compat and _tl_compat.string or string

local ffi = require("ffi")
local jit = require("jit")
local asm = {}

ffi.cdef([[
   void *mmap(void *, size_t, int, int, int, int64_t);
   int mprotect(void *, size_t, int);
   int munmap(void *, size_t);
   void sys_icache_invalidate(void *, size_t);
   void __clear_cache(void *, void *);
]])








local libc = ffi.C
local abi = jit.os .. "/" .. jit.arch
local cache = {}
local count = 0

local function prepare(code, argc)
   local bytes = code:gsub("%x%x", function(pair)
      return string.char(tonumber(pair, 16))
   end)
   local size = #bytes
   local signature = "int (*)(" .. (argc == 0 and "void" or "int" .. (", int"):rep(argc - 1)) .. ")"
   local fn = ffi.typeof(signature)
   local anonymous = jit.os == "OSX" and 0x1000 or 0x20
   local mem = libc.mmap(nil, size, 3, anonymous + 2, -1, 0)
   if mem == ffi.cast("void *", -1) then error("asm!: mmap failed") end
   local function release()
      libc.munmap(mem, size)
   end
   local entry = ffi.gc(ffi.cast(fn, mem), release)
   ffi.copy(mem, bytes, size)
   if jit.arch == "arm64" then
      if jit.os == "OSX" then
         libc.sys_icache_invalidate(mem, size)
      else
         (ffi.load("libgcc_s.so.1")).__clear_cache(mem, (ffi.cast("char *", mem)) + size)
      end
   end
   if libc.mprotect(mem, size, 5) ~= 0 then error("asm!: mprotect failed") end
   return entry
end

function asm.run(target, code, ...)
   if target ~= abi then error("asm!: compiled for " .. target .. ", running on " .. abi) end
   local argc = select("#", ...)
   local entries = cache[code]
   if not entries then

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
   return (entry)(...)
end

return asm
