local tl = require("teal.api.v2")
local x64 = jit.arch == "x64"
local supported = (x64 or jit.arch == "arm64") and (jit.os == "Linux" or jit.os == "OSX")
local installed = package.searchpath("teal.dynasm.dynasm", package.path)

local function rejects(source, message)
   local _, errors = tl.parse("return " .. source, "asm.tl")
   assert.is_true(#errors > 0)
   assert.matches(message, errors[1].msg, 1, true)
end

local function check(source)
   local ast, errors = tl.parse(source, "asm.tl")
   assert.same({}, errors)
   return tl.check(ast, "asm.tl", { gen_target = "luajit", gen_compat = "off" })
end

local function compile(source)
   local result = check(source)
   assert.same({}, result.type_errors)
   local code = assert(tl.generate(result.ast, "luajit"))
   assert.matches('require("teal.asm").run', code, 1, true)
   return assert(loadstring(code))
end

describe("asm! syntax", function()
   it("requires instruction syntax", function()
      rejects('asm!("ret")', "expected a nonempty")
      rejects("asm! {}", "expected a nonempty")
      rejects("asm! { mov eax, $ }", "expected a name")
      rejects("asm! { nop", "expected '}'")
   end)

   it("leaves ordinary macros named asm alone", function()
      local result = check([[
         local macro asm!(x: Expression) return x end
         return asm!{3, 4}
      ]])
      assert.same({}, result.type_errors)
      assert.same({3, 4}, assert(loadstring(tl.generate(result.ast, "luajit")))())
   end)

   it("diagnoses an unsupported host or missing backend on use", function()
      if not supported then
         rejects("asm! { nop }", "requires x64 or arm64")
      elseif not installed then
         rejects("asm! { nop }", "make dynasm")
      end
   end)
end)

describe("asm! with DynASM", function()
   if not supported or not installed then
      pending("requires make dynasm and a supported LuaJIT host")
      return
   end

   it("executes a block with an implicit return and a selected output", function()
      local code = x64 and "mov edx, 42; out edx" or "mov w2, #42; out w2"
      assert.equals(42, compile("return asm! { " .. code .. " }")())
   end)

   it("splices scoped expressions once, taking one value from each", function()
      local code = x64 and [[
         mov eax, $(next_value())
         add eax, $x
         add eax, $x
      ]] or [[
         add w0, $(next_value()), $x
         add w0, w0, $x
      ]]
      local run = compile([[
         local counter = 0
         local function next_value(): (integer, integer)
            counter = counter + 1
            return 2, 3
         end
         local x = 20
         local answer: integer = asm! {
      ]] .. code .. [[
         }
         return answer, counter
      ]])
      assert.same({42, 1}, {run()})
   end)

   it("expands nested macros and reuses a block across calls", function()
      local code = x64 and "mov eax, $(inc!(x)); ret" or "mov w0, $(inc!(x)); ret"
      local run = compile([[
         local macro inc!(a: Expression) return `$a + 1` end
         return function(x: integer): integer
            return asm! { ]] .. code .. [[ }
         end
      ]])()
      assert.equals(42, run(41))
      assert.equals(-1, run(-2))
   end)

   it("links forward and backward labels across multiple put calls", function()
      local code = x64 and [[
         mov eax, 0
         jmp >2
         1:
         add eax, 1
         2:
         cmp eax, 42
         jl <1
      ]] or [[
         mov w0, #0
         b >2
         1:
         add w0, w0, #1
         2:
         cmp w0, #42
         blt <1
      ]]
      code = code:gsub("2:", ("2:\n" .. ("3:; nop\n"):rep(40)))
      assert.equals(42, compile("return asm! {\n" .. code .. "}")())
   end)

   it("checks input types at the splice", function()
      local code = x64 and "mov eax, $x" or "mov w0, $x"
      local result = check('local x = "bad"\nreturn asm! {\n' .. code .. '\n}')
      assert.equals(1, #result.type_errors)
      assert.matches("expected integer", result.type_errors[1].msg, 1, true)
      assert.equals(3, result.type_errors[1].y)
   end)

   it("reports assembler and linker errors without poisoning the next block", function()
      rejects("asm! { invalid_opcode }", "unknown statement")
      rejects(x64 and "asm! { jmp >1 }" or "asm! { b >1 }", "DynASM link failed")
      rejects(x64 and "asm! { mov eax, symbol }" or "asm! { mov w0, #symbol }", "static operands")
      rejects('asm! { .include "file" }', "expected an instruction")
      rejects("asm! { out eax; ret }", "out must name")
      rejects("asm! { mov $a,$b; mov $c,$d; mov $e,$f; mov $g,$h; mov $i,$j }", "too many inputs")
      local code = x64 and "xor eax, eax" or "mov w0, #0"
      assert.equals(0, compile("return asm! { " .. code .. " }")())
   end)
end)
