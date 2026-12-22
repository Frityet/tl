local tl = require("teal.api.v2")

local function compile(source, target, compat)
   local env = assert(tl.new_env({defaults = {
      gen_target = target, gen_compat = compat or "off", feat_strict_nil = "on",
   }}))
   local code, result = tl.gen(source, env)
   assert.same({}, result.syntax_errors)
   assert.same({}, result.type_errors)
   return assert(code)
end

-- The compiler runs on LuaJIT. These cases only use standard Lua syntax that
-- its parser also accepts once the extensions have been lowered.
for _, target in ipairs({"5.1", "5.3", "5.4", "5.5"}) do
   describe("LuaJIT extensions targeting Lua " .. target, function()
      local function run(source)
         local code = compile(source, target)
         return assert(loadstring(code))()
      end

      it("adjusts optional calls, coalescing and both conditional branches to one result", function()
         assert.same({1, 1, 1, 1, 1, 1}, {run([[
            local function many(): integer, string return 3, "extra" end
            local function empty() end
            local t = { many = many }
            return select("#", nil ?? many()), select("#", true ? many() : 0),
                   select("#", false ? 0 : many()), select("#", many?.()),
                   select("#", t?.many()), select("#", empty?.())
         ]])})
      end)

      it("forwards varargs in bases, keys, call arguments and lazy branches", function()
         assert.same({"arg", "arg", "arg", "arg"}, {run([[
            local function first(xs: {string}): string return xs[1] end
            local function f(...: string): string?, string?, string?, string?
               local m: {string:string}? = { arg = "arg" }
               return ({...})?.[1], m?.[first({...})], first?.({...}),
                      nil ?? (true ? first({...}) : "unused")
            end
            return f("arg")
         ]])})
      end)

      it("keeps a source binding named arg visible alongside varargs", function()
         assert.same({15, "hit", 3}, {run([[
            local function nested(...: string): integer, string?, integer
               local arg = 10
               local function bump(): integer arg += 1; return 1 end
               local first = true ? bump() + arg + select("#", ...) : 0
               local value = nil ?? ({...})?.[1]
               return first, value, select("#", ...)
            end
            return nested("hit", "two", "three")
         ]])})
      end)

      it("keeps source names visible in compound assignments and lazy expressions", function()
         assert.same({19, 16, 16}, {run([[
            local _tl_o1 = 2
            local _tl_v = 16
            local t: {integer:integer}? = { [2] = 3 }
            t?.[_tl_o1] += _tl_v
            return t?.[_tl_o1], nil ?? _tl_v, true ? _tl_v : 0
         ]])})
      end)

      it("preserves local and upvalue addresses when a key or RHS rebinds them", function()
         assert.same({10, 10, 20, 8}, {run([[
            local a, b = {9, 10}, {20, 30}
            local t, k = a, 1
            local function change(): integer t, k = b, 2; return 1 end
            t[k] += change()
            t, k = a, 1
            local function inner() t?.[k] += change() end
            inner()
            t = a
            local read = t?.[change()]
            local bits = 8
            local function shift(): integer bits = 16; return 1 end
            bits ~>>= shift()
            return a[1], b[2], read, bits
         ]])})
      end)

      it("preserves repeat bindings across continue and checks the condition once", function()
         assert.same({42, 1}, {run([[
            local x = 10
            local sum, tests = 0, 0
            local function done(v: integer): boolean tests += 1; return v == 0 end
            repeat
               if tests > 1 then break end
               local function before(): integer return x end
               local x = x + 1
               local function after(): integer return x end
               sum += before() + after()
               if tests == 0 then continue end
               break
            until done(x)
            return sum, tests
         ]])})
      end)

      it("allows a direct return after a continue in the same loop", function()
         assert.equals(3, run([[
            for i = 1, 4 do
               if i < 3 then continue end
               return i
            end
            return 0
         ]]))
      end)

      it("sign extends 32-bit arithmetic shifts and masks the shift count", function()
         assert.same({-1, -2, 2, -2, -4, 1, 0}, {run([[
            local math = { floor = || -> 100 }
            local x: integer = 0xfffffff0
            x ~>>= 34
            return 0xffffffff ~>> 64, (-4) ~>> 33, 1.5 ~>> 0, (-1.5) ~>> 0, x,
                   9007199254740994.0 ~>> 0, (1 / 0) ~>> 0
         ]])})
      end)

      it("reports unrepresentable literals through the checker and direct generator", function()
         local literals = {"2i", target == "5.1" and "9007199254740993LL" or "18446744073709551615ULL"}
         for _, literal in ipairs(literals) do
            local source = "return " .. literal
            local ast = assert(tl.parse(source, "literal.tl"))
            local result = assert(tl.check(ast, "literal.tl", {gen_target = target, gen_compat = "off"}))
            assert.equals(1, #result.type_errors)
            local code, err = tl.generate(ast, target)
            assert.is_nil(code)
            assert.matches("literal.tl:1:8:", err, 1, true)
            assert.matches(result.type_errors[1].msg, err, 1, true)
         end
      end)
   end)
end

describe("portable literal and bit generation", function()
   it("keeps binary and suffixed integer precision across compiler and target VMs", function()
      local bits = "0b1" .. ("0"):rep(59) .. "11"
      for _, target in ipairs({"5.3", "5.4", "5.5"}) do
         local code = compile("return " .. bits .. ", 9223372036854775807LL", target)
         assert.matches("0x2000000000000003", code, 1, true)
         assert.matches("0x7fffffffffffffff", code, 1, true)
      end
      local code = compile("return 0xffffffffffffffffLL, 9007199254740994ULL, 0x_1.8p_+2", "5.1")
      assert.not_matches("[pP][+-]", code)
      assert.same({-1, 9007199254740994, 6}, {assert(loadstring(code))()})
   end)

   it("runs every 5.1 bit operation without bit libraries in all compatibility modes", function()
      local source = [[
         local function mask(): integer, integer return 3, 0 end
         local a = 7
         a &= mask()
         a |= 8
         a ~= 2
         a <<= 33
         a >>= 1
         return a, ~0, -1 >> 0, (-1) >> 1, 7 & mask(), 1 << -31, -1 ~>> 63
      ]]
      for _, compat in ipairs({"off", "optional", "required"}) do
         local code = compile(source, "5.1", compat)
         local f = assert(loadstring(code))
         setfenv(f, {math = math})
         assert.same({9, -1, -1, 2147483647, 3, 2, -1}, {f()})
      end
   end)

   it("rejects multiple assignment targets when a safe check would guard the assignment", function()
      for _, lhs in ipairs({"a?.x, b", "b, a?.x"}) do
         local _, errs = tl.parse(lhs .. " = 1, 2", "assignment.tl")
         assert.matches("optional assignment requires a single target", errs[1].msg, 1, true)
      end
   end)
end)
