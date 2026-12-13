local tl = require("teal.api.v2")
local x64 = jit.arch == "x64"
local supported = (x64 or jit.arch == "arm64") and (jit.os == "Linux" or jit.os == "OSX")
local installed = package.searchpath("auxlib.dynasm.dynasm", package.path)
local import = 'local macro asm! = require("auxlib.asm").asm!\n'

local function rejects(source, message)
   local _, errors = tl.parse(import .. "return " .. source, "asm.tl")
   assert.is_true(#errors > 0, source)
   assert.matches(message, errors[1].msg, 1, true)
end

local function check(source)
   local ast, errors = tl.parse(import .. source, "asm.tl")
   assert.same({}, errors)
   return tl.check(ast, "asm.tl", { gen_target = "luajit", gen_compat = "off", feat_strict_nil = "on" })
end

local function compile(source)
   local result = check(source)
   assert.same({}, result.type_errors)
   local code = assert(tl.generate(result.ast, "luajit"))
   assert.matches('require("auxlib.asm").run', code, 1, true)
   assert.not_matches("asm_backend", code, 1, true)
   assert.not_matches("input(", code, 1, true)
   return assert(loadstring(code))
end

describe("auxlib.asm", function()
   it("requires an ordinary macro import", function()
      local _, errors = tl.parse("return asm!{nop()}", "asm.tl")
      assert.matches("unknown macro 'asm'", errors[1].msg, 1, true)
   end)

   if not supported then
      it("reports unsupported hosts", function()
         rejects("asm! { nop() }", "requires x64 or arm64")
      end)
      return
   end

   it("validates Teal syntax before loading DynASM", function()
      rejects('asm!("ret")', "expected a nonempty")
      rejects("asm! {}", "expected a nonempty")
      rejects("asm! { key = nop() }", "expected an instruction list")
      rejects("asm! { 42 }", "expected an instruction call")
      rejects("asm! { mov(eax, input()) }", "expected input(expression)")
      rejects("asm! { label(a), label(a) }", "duplicate label")
      rejects("asm! { out(eax), ret() }", "out must name")
      rejects("asm! { out(unknown) }", "expected a 32-bit result")
      rejects("asm! { mov(input(a), input(b), input(c), input(d), input(e), input(f), input(g), input(h), input(i)) }",
         "too many inputs")
   end)

   if not installed then
      it("explains how to install the optional backend", function()
         rejects("asm! { nop() }", "make dynasm")
      end)
      return
   end

   it("uses table syntax and selects a result register", function()
      local code = x64 and "mov(edx, 42), out(edx)" or "mov(w2, 42), out(w2)"
      assert.equals(42, compile("return asm! { " .. code .. " }")())
   end)

   it("evaluates inputs once in source order and takes only their first result", function()
      local code = x64 and [[
         mov(eax, input(next_value(1)))
         add(eax, input(x))
         add(eax, input(x))
         add(eax, input(next_value(2)))
      ]] or [[
         add(w0, input(next_value(1)), input(x))
         add(w0, w0, input(x))
         add(w0, w0, input(next_value(2)))
      ]]
      local run = compile([[
         local order = 0
         local function next_value(n: integer): (integer, integer)
            order = order * 10 + n
            return 1, 100
         end
         local x = 20
         local answer: integer = asm!(do
      ]] .. code .. [[
         end)
         return answer, order
      ]])
      assert.same({42, 12}, {run()})
   end)

   it("expands nested macros and reuses a block across calls", function()
      local code = x64 and "mov(eax, input(inc!(x))), ret()" or "mov(w0, input(inc!(x))), ret()"
      local run = compile([[
         local macro inc!(a: Expression) return `$a + 1` end
         return function(x: integer): integer
            return asm! { ]] .. code .. [[ }
         end
      ]])()
      assert.equals(42, run(41))
      assert.equals(-1, run(-2))
   end)

   it("links Teal labels in both directions and accepts a return statement", function()
      local code = x64 and [[
         mov(eax, 0)
         jmp(test_value)
         ::again::
         add(eax, 1)
         ::test_value::
         cmp(eax, 42)
         jl(again)
         return eax
      ]] or [[
         mov(w0, 0)
         b(test_value)
         ::again::
         add(w0, w0, 1)
         ::test_value::
         cmp(w0, 42)
         blt(again)
         return w0
      ]]
      assert.equals(42, compile("return asm!(do\n" .. code .. "end)")())
   end)

   it("links named table labels across multiple DynASM action batches", function()
      local jump = x64 and "jmp(done), " or "b(done), "
      local result = x64 and "mov(eax, 42)" or "mov(w0, 42)"
      local code = jump:rep(32) .. "label(done), " .. result
      assert.equals(42, compile("return asm! { " .. code .. " }")())
   end)

   it("checks the type of the original input", function()
      local code = x64 and "mov(eax, input(x))" or "mov(w0, input(x))"
      local result = check('local x = "bad"\nreturn asm! {\n' .. code .. '\n}')
      assert.equals(1, #result.type_errors)
      assert.matches("expected integer", result.type_errors[1].msg, 1, true)
      assert.equals(4, result.type_errors[1].y)
   end)

   it("reports assembler errors at compile time and keeps subsequent calls usable", function()
      rejects("asm! { invalid_opcode() }", "unknown statement")
      rejects(x64 and "asm! { mov(eax, symbol) }" or "asm! { mov(w0, symbol) }",
         x64 and "static operands" or "asm!:")
      local code = x64 and "xor(eax, eax)" or "mov(w0, 0)"
      assert.equals(0, compile("return asm! { " .. code .. " }")())
   end)
end)
