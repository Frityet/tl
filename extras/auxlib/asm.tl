--#pragma strict_nil on
-- Runtime for generated asm! calls. The assembler is only needed at compile time.
local ffi = require("ffi")
local jit = require("jit")
local record Asm end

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
local type Entries = {integer:ffi.CData | nil}
local cache: {string:Entries} = {}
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

function Asm.run(target: string, code: string, ...: integer): integer
   if target ~= abi then error("asm!: compiled for " .. target .. ", running on " .. abi) end
   local argc = select("#", ...)
   local entries: Entries = cache[code]
   if not entries then
      -- Bound executable mappings even in long-lived Lua states.
      if count == 128 then cache = {}; count = 0 end
      entries = {}
      cache[code] = entries
      count = count + 1
   end
   local entry: ffi.CData | nil = entries[argc]
   if not entry then
      entry = prepare(code, argc)
      entries[argc] = entry
   end
   return (entry as function(...: integer): integer)(...)
end

--- Assemble ordinary Teal calls at expansion time, leaving only the native
--- call and its input expressions in the generated Lua.
macro Asm.asm!(body: Statement | Expression): Expression
   local B = BLOCK_INDEXES
   local host = require("jit")
   local x64 = host.arch == "x64"
   local function fail(message)
      error("asm!: " .. message, 0)
   end
   if (not x64 and host.arch ~= "arm64") or (host.os ~= "Linux" and host.os ~= "OSX") then
      fail("requires x64 or arm64 LuaJIT on Linux or macOS")
   end

   -- Both a table constructor and a statement block use existing Teal syntax.
   local instructions = {}
   if body.kind == "literal_table" then
      for _, item in ipairs(body) do
         if not item[B.LITERAL_TABLE_ITEM.IMPLICIT_KEY] then fail("expected an instruction list") end
         table.insert(instructions, item[B.LITERAL_TABLE_ITEM.VALUE])
      end
   elseif body.kind == "statements" then
      if #body == 1 and body[1].kind == "do" then body = body[1][B.DO.BODY] end
      for _, statement in ipairs(body) do
         if statement.kind ~= ";" and statement.kind ~= "comment" then
            table.insert(instructions, statement)
         end
      end
   elseif body.kind == "op_funcall" then
      instructions[1] = body
   end
   if #instructions == 0 then fail("expected a nonempty list of instruction calls") end

   local registers = x64 and {"edi", "esi", "edx", "ecx", "r8d", "r9d"}
      or {"w0", "w1", "w2", "w3", "w4", "w5", "w6", "w7"}
   local result = x64 and "eax" or "w0"
   local target = to_block(host.os .. "/" .. host.arch)
   local call = `require("auxlib.asm").run($target, "")`
   local args = call[B.OP.E2]
   local bindings = {}
   local function input(value)
      local name = value.kind == "identifier" and value.tk
      if name and bindings[name] then return bindings[name] end
      local reg = registers[#args - 1]
      if not reg then fail("too many inputs (maximum " .. #registers .. ")") end
      -- Parenthesize computed inputs so the last argument cannot expand
      -- a multi-return call into extra native arguments.
      table.insert(args, name and value or `($value)`)
      if name then bindings[name] = reg end
      return reg
   end

   local function identifier(node)
      if not node or node.kind ~= "identifier" or not node.tk:match("^[%a_][%w_]*$") then
         fail("expected a name")
      end
      return node.tk
   end

   -- Resolve names to DynASM's directional local labels in a separate pass.
   local labels, next_label = {}, 1
   for i, ins in ipairs(instructions) do
      local name
      if ins.kind == "label" then
         name = identifier(ins[B.LABEL.NAME])
      elseif ins.kind == "op_funcall" and ins[B.OP.E1].tk == "label" then
         local params = ins[B.OP.E2]
         if #params ~= 1 then fail("label expects one name") end
         name = identifier(params[1])
      end
      if name then
         if labels[name] then fail("duplicate label " .. name) end
         if next_label > 9 then fail("at most nine local labels are supported") end
         labels[name] = {position = i, id = tostring(next_label)}
         next_label = next_label + 1
      end
   end

   local function operand(node, op, index)
      if node.kind == "identifier" then
         local name = identifier(node)
         local label = labels[name]
         if label then
            if x64 and not (op:match("^j") or op == "call" or op:match("^loop")) then
               fail("a local label must be a branch target")
            end
            return (index < label.position and ">" or "<") .. label.id
         end
         return name
      elseif node.kind == "op_funcall" then
         local name = identifier(node[B.OP.E1])
         local params = node[B.OP.E2]
         if name == "input" and #params == 1 then return input(params[1]) end
         fail("expected input(expression)")
      end
      local negative = node.kind == "op_unm"
      if negative then node = node[B.OP.E1] end
      if node.kind ~= "integer" or not node.tk:match("^[%dxXa-fA-F_]+$") then
         fail("expected a register, integer or input(expression)")
      end
      return (x64 and "" or "#") .. (negative and "-" or "") .. (node.tk:gsub("_", ""))
   end

   local function result_register(name)
      if x64 then
         return name:match("^e[abcd]x$") or name:match("^e[sd]i$") or name == "ebp" or name == "esp"
            or name:match("^r[89]d$") or name:match("^r1[0-5]d$")
      end
      return name:match("^w%d$") or name:match("^w[12]%d$") or name == "w30" or name == "wzr"
   end

   local lines = {"|.arch " .. host.arch, "|.actionlist actions"}
   local locations = {}
   for i, ins in ipairs(instructions) do
      local op, params
      if ins.kind == "op_funcall" then
         op, params = identifier(ins[B.OP.E1]), ins[B.OP.E2]
      elseif ins.kind == "label" then
         op, params = "label", {ins[B.LABEL.NAME]}
      elseif ins.kind == "return" then
         op, params = "out", ins[B.RETURN.EXPS]
      else
         fail("expected an instruction call, label or return")
      end
      local line
      if op == "label" then
         line = labels[params[1].tk].id .. ":"
      elseif op == "out" then
         if i ~= #instructions or not params or #params ~= 1 then fail("out must name one final register") end
         local reg = identifier(params[1])
         if not result_register(reg) then fail("expected a 32-bit result register") end
         if reg ~= result then line = "mov " .. result .. ", " .. reg end
      else
         if op == "and_" or op == "or_" or op == "not_" then op = op:sub(1, -2) end
         local operands = {}
         for j, value in ipairs(params) do operands[j] = operand(value, op, i) end
         line = op .. " " .. table.concat(operands, ", ")
      end
      if line then
         table.insert(lines, "|" .. line)
         locations[#lines] = ins.y
      end
   end
   if not lines[#lines]:match("^|ret%s*$") then table.insert(lines, "|ret") end
   local backend = require("auxlib.asm_backend")
   args[2] = to_block(backend.encode(lines, locations))
   return call
end

return Asm
