local util = require("spec.util")

describe("coroutine", function()
   describe("create", function()
      it("returns a thread", util.check([[
         local t: thread = coroutine.create(function() end)
      ]]))
   end)

   describe("isyieldable", function()
      it("returns a boolean", util.check([[
         local b: boolean = coroutine.isyieldable()
      ]]))

   end)

   describe("resume", function()
      it("returns a boolean", util.check([[
         local t = coroutine.create(function() end)
         local ok: boolean = coroutine.resume(t)
      ]]))

   end)

   describe("running", function()
      it("returns a thread and boolean", util.check([[
         local t, is_main: thread, boolean = coroutine.running()
      ]]))

   end)

   describe("status", function()
      it("returns a string", util.check([[
         local t = coroutine.create(function() end)
         local s: string = coroutine.status(t)
      ]]))

   end)

   describe("wrap", function()
      it("returns a function", util.check([[
         local f: function = coroutine.wrap(function() end)
      ]]))

      it("infers yields of anonymous and named bodies independently of their return types", util.check([[
         --#pragma strict_nil on
         local function emit<T>(n: T) coroutine.yield(n, "word") end
         local function body()
            local function nested() coroutine.yield(false) end
            emit(2)
         end
         local f = coroutine.wrap(body)
         local n, s: integer | nil, string | nil = f()
         local g = coroutine.wrap(function(): string coroutine.yield(1); return "done" end)
         local v: integer | string = g()
         print(n, s, v)
      ]]))

      it("includes completion in the result of a yield-only wrapper", util.check_type_error([[
         --#pragma strict_nil on
         local next_number = coroutine.wrap(function() coroutine.yield(2) end)
         local required: integer = next_number()
      ]], {{ y = 3, msg = "expected integer" }}))

   end)

   describe("yield", function()
      it("exists", util.check([[
         coroutine.create(function()
            coroutine.yield()
         end)
      ]]))

   end)
end)
