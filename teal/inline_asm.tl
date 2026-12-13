--#pragma strict_nil off
local block = require("teal.block")
local type Block = block.Block
local B = block.BLOCK_INDEXES
local ffi = require("ffi")
local jit = require("jit")

local record inline_asm end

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
   local path = package.searchpath("teal.dynasm.dynasm", package.path)
   if not path then fail("build DynASM with make dynasm DYNASM_DIR=/path/to/LuaJIT/dynasm") end
   directory = path:match("^(.*[/])dynasm.lua$")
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
local function preprocess(lines: {string}, body: Block): string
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
         -- The first two lines are the architecture and action-list directives.
         local source = number and body[(tonumber(number) as integer) - 2]
         fail((source and ("line " .. source.y .. ": ") or "") .. (message or "DynASM preprocessing failed"))
      end },
   }
   env._G = env
   setmetatable(env, { __index = _G })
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

local function encode(lines: {string}, body: Block): string
   setup()
   local output = preprocess(lines, body)
   if tonumber(output:match("DASM_VERSION != (%d+)")) ~= encoder.tl_dasm_version() then
      fail("DynASM version mismatch")
   end
   -- Consume only the static action array and argument-free dasm_put calls.
   -- A nonconstant immediate would otherwise become a C vararg expression.
   local length, data, calls = output:match("actions%[(%d+)%] = {([^}]+)};(.*)")
   if not data then fail("missing DynASM action list") end
   local words: {integer} = {}
   for word in data:gmatch("[^,%s]+") do
      table.insert(words, assert(tonumber(word) as integer))
   end
   if #words ~= tonumber(length) then fail("invalid DynASM action list") end
   local actions: ffi.CData = ffi.new(jit.arch == "x64" and "uint8_t[?]" or "uint32_t[?]", #words, words)
   local offsets: {integer} = {}
   for line in calls:gmatch("[^\n]+") do
      local offset = tonumber(line:match("^dasm_put%(Dst, (%d+)%);$")) as integer
      if not offset or offset >= #words then fail("expected static operands, use $name or $(expression) for Teal values") end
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
   return (bytes:gsub(".", function(c: string): string return ("%02x"):format(c:byte()) end))
end

local registers = jit.arch == "x64" and {"edi", "esi", "edx", "ecx", "r8d", "r9d"}
   or {"w0", "w1", "w2", "w3", "w4", "w5", "w6", "w7"}
local result = jit.arch == "x64" and "eax" or "w0"

local function result_register(reg: string): boolean
   if jit.arch == "x64" then
      return reg:match("^e[abcd]x$") ~= nil or reg:match("^e[sd]i$") ~= nil or reg == "ebp" or reg == "esp"
         or reg:match("^r[89]d$") ~= nil or reg:match("^r1[0-5]d$") ~= nil
   end
   return reg:match("^w%d$") ~= nil or reg:match("^w[12]%d$") ~= nil or reg == "w30" or reg == "wzr"
end

function inline_asm.expand(body: Block): Block
   if body.kind ~= "asm_body" or #body == 0 then fail("expected a nonempty asm! { ... } block") end
   if (jit.arch ~= "x64" and jit.arch ~= "arm64") or (jit.os ~= "Linux" and jit.os ~= "OSX") then
      fail("requires x64 or arm64 LuaJIT on Linux or macOS")
   end

   local function at(kind: block.BlockKind, tk: string): Block
      return {kind = kind, tk = tk, f = body.f, y = body.y, x = body.x}
   end
   local args = at("expression_list", "(")
   args[1] = at("string", string.format("%q", jit.os .. "/" .. jit.arch))
   args[2] = at("string", "")
   local names: {string:string} = {}
   local function input(value: Block): string
      local name = value.kind == "identifier" and value.tk
      if name and names[name] then return names[name] end
      local reg = registers[#args - 1]
      if not reg then fail("too many inputs (maximum " .. #registers .. ")") end
      table.insert(args, value)
      if name then names[name] = reg end
      return reg
   end

   local lines = {"|.arch " .. jit.arch, "|.actionlist actions"}
   for i, ins in ipairs(body) do
      local op = ins.tk
      if op:match("^[1-9]$") and #ins == 1 and ins[1].tk == ":" then
         table.insert(lines, "|" .. op .. ":")
      elseif op == "out" then
         if i ~= #body or #ins ~= 1 or not result_register(ins[1].tk) then
            fail("out must name one 32-bit result register at the end of the block")
         end
         if ins[1].tk ~= result then table.insert(lines, "|mov " .. result .. ", " .. ins[1].tk) end
      else
         if not op:match("^%a[%w_]*$") then fail("expected an instruction or local label") end
         local parts: {string} = {}
         for j, token in ipairs(ins) do
            local tk = token.tk
            if tk == "$" and token[1] then
               tk = input(token[1])
            elseif tk == "extern" or not (tk:match("^[%w_]+$") or tk:match("^[,%[%]+*#<>!%-]$")) then
               fail("unsupported operand '" .. tk .. "'")
            end
            if j > 1 and parts[j-1]:match("[%w_%]]$") and tk:match("^[%w_%[]") then
               tk = " " .. tk
            end
            parts[j] = tk
         end
         local operands = table.concat(parts)
         if operands:find("->", 1, true) or (jit.arch == "x64" and operands:find("[<>]") and
            not (op:match("^j") or op == "call" or op:match("^loop"))) then
            fail("use local branch labels such as >1 or <1")
         end
         table.insert(lines, "|" .. op .. " " .. operands)
      end
   end
   if body[#body].tk ~= "ret" then table.insert(lines, "|ret") end
   args[2].tk = string.format("%q", encode(lines, body))

   local module = at("op_funcall", "(")
   module[B.OP.E1] = at("identifier", "require")
   module[B.OP.E2] = at("expression_list", "(")
   module[B.OP.E2][1] = at("string", '"teal.asm"')
   local field = at("op_dot", ".")
   field[B.OP.E1] = module
   field[B.OP.E2] = at("identifier", "run")
   local call = at("op_funcall", "(")
   call[B.OP.E1] = field
   call[B.OP.E2] = args
   return call
end

return inline_asm
