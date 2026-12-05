local util = require("spec.util")

describe("<", function()
   it("checks every pair of union alternatives for ordered comparisons", util.check([[
      local interface Ordered
         metamethod __lt: function(lhs: integer, rhs: self): boolean
         metamethod __lt: function(lhs: self, rhs: integer | Ordered): boolean
         metamethod __le: function(lhs: integer, rhs: self): boolean
         metamethod __le: function(lhs: self, rhs: integer | Ordered): boolean
      end

      local function compare(a: integer | Ordered, b: integer | Ordered): boolean
         return a < b and a > b and a <= b and a >= b
      end
      return compare
   ]]))

   it("rejects a union with an incomparable alternative", util.check_type_error([[
      local function compare(a: integer, b: integer | string): boolean
         return a < b
      end
      return compare
   ]], {
      { y = 2, msg = "cannot use operator '<' for types integer and integer | string" },
   }))

   it("ok", util.check([[
      local x = 1
      local y = 2
      local z = true
      if x < y then
         z = false
      end
   ]]))

   it("fail", util.check_type_error([[
      local x = 1
      local y = "hello"
      local z = true
      if x < y then
         z = false
      end
   ]], {
      { msg = "cannot use operator '<' for types integer and string" }
   }))

   it("fails with not gotcha", util.check_type_error([[
      local x = 10
      local y = 20
      if not x < y then
         print("wat")
      end
   ]], {
      { msg = "cannot use operator '<' for types boolean and integer" }
   }))

   it("< on aliases to comparable types return boolean", util.check([[
      local type Test = integer

      local function f(a: Test, b: Test) : boolean
         return a < b
      end
   ]]))
end)
