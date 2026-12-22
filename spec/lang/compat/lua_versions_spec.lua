local util = require("spec.util")

describe("Lua version compatibility", function()
   -- integral operators
   it("generates compat code for // operator", util.gen([[
      local function hello(n: number): number
         return 9
      end

      local x = 124 // 3
      local x = hello(12) // hello(hello(12) // 12)
   ]], [[
      local function hello(n)
         return 9
      end

      local x = math.floor(124 / 3)
      local x = math.floor(hello(12) / hello(math.floor(hello(12) / 12)))
   ]], "5.1"))

   local function run_bits(code)
      local tl = require("teal.api.v2")
      local env = assert(tl.new_env({ defaults = { gen_target = "5.1" } }))
      local output, result = tl.gen(code, env)
      assert.same({}, result.syntax_errors)
      assert.same({}, result.type_errors)
      local f = assert(loadstring(output))
      setfenv(f, { math = math })
      return f()
   end

   it("generates compat code for bitwise operators", function()
      assert.equals(2, run_bits("local c = 0xcafebabe; return 2 & (c >> ~4 | 0xff)"))
   end)

   it("distinguishes unary and binary '~' operators", function()
      local x, y = run_bits("local c = 0xcafebabe; return c ~ 0xff, ~c ~ c")
      assert.equals(-889275839, x)
      assert.equals(-1, y)
   end)

   it("generates compat code for bitwise unary operator metamethods", util.gen([[

      local type Rec = record
         x: number
         metamethod __bnot: function(Rec): number
      end

      local rec_mt: metatable<Rec> = {
         __bnot = function(self: Rec): number
            return -self.x
         end
      }

      local r = setmetatable({} as Rec, rec_mt)

      print((~r) * 2)
   ]], [[
      local _tl_mt = function(m, s, a, b) return (getmetatable(s == 1 and a or b)[m](a, b)) end





      local rec_mt = {
         __bnot = function(self)
            return -self.x
         end,
      }

      local r = setmetatable({}, rec_mt)

      print((_tl_mt("__bnot", 1, r)) * 2)
   ]], "5.1"))

   it("generates compat code for bitwise binary operator metamethods", util.gen([[

      local type Rec = record
         x: number
         metamethod __shl: function(Rec, Rec): number
      end

      local rec_mt: metatable<Rec> = {
         __shl = function(a: Rec, b: Rec): number
            return a.x + b.x
         end
      }

      local r = setmetatable({} as Rec, rec_mt)
      local s = setmetatable({} as Rec, rec_mt)

      print(r << s)
   ]], [[
      local _tl_mt = function(m, s, a, b) return (getmetatable(s == 1 and a or b)[m](a, b)) end





      local rec_mt = {
         __shl = function(a, b)
            return a.x + b.x
         end,
      }

      local r = setmetatable({}, rec_mt)
      local s = setmetatable({}, rec_mt)

      print(_tl_mt("__shl", 1, r, s))
   ]], "5.1"))

   it("generates compat code for the binary '~' operator metamethod", util.gen([[

      local type Rec = record
         x: number
         metamethod __bxor: function(Rec, Rec): number
      end

      local rec_mt: metatable<Rec> = {
         __bxor = function(a: Rec, b: Rec): number
            return a.x + b.x
         end
      }

      local r = setmetatable({} as Rec, rec_mt)
      local s = setmetatable({} as Rec, rec_mt)

      print(r ~ s)
   ]], [[
      local _tl_mt = function(m, s, a, b) return (getmetatable(s == 1 and a or b)[m](a, b)) end





      local rec_mt = {
         __bxor = function(a, b)
            return a.x + b.x
         end,
      }

      local r = setmetatable({}, rec_mt)
      local s = setmetatable({}, rec_mt)

      print(_tl_mt("__bxor", 1, r, s))
   ]], "5.1"))

   -- varargs
   it("generates compatibility code for named varargs with Lua 5.1", util.gen([[

      local function test(...args: boolean): integer, boolean
         return args.n, args[1]
      end
   ]], [[
      local _tl_table_pack = table.pack or function(...) return { n = select("#", ...), ... } end
      local function test(...) local args = _tl_table_pack(...)
         return args.n, args[1]
      end
   ]], "5.1"))

   it("generates compatibility code for named varargs with Lua 5.3", util.gen([[

      local function test(...args: boolean): integer, boolean
         return args.n, args[1]
      end
   ]], [[
      local _tl_table_pack = table.pack or function(...) return { n = select("#", ...), ... } end
      local function test(...) local args = _tl_table_pack(...)
         return args.n, args[1]
      end
   ]], "5.3"))

   it("generates compatibility code for named varargs with Lua 5.4", util.gen([[

      local function test(...args: boolean): integer, boolean
         return args.n, args[1]
      end
   ]], [[

      local function test(...) local args = table.pack(...)
         return args.n, args[1]
      end
   ]], "5.4"))

   it("does not generate compatibility code for named varargs with Lua 5.5", util.gen([[

      local function test(...args: boolean): integer, boolean
         return args.n, args[1]
      end
   ]], [[

      local function test(...args)
         return args.n, args[1]
      end
   ]], "5.5"))
end)
