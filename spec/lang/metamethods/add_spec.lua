local util = require("spec.util")

describe("binary metamethod __add", function()
   it("can be set on a record", util.check([[
      local type Rec = record
         x: number
         metamethod __call: function(Rec, string, number): string
         metamethod __add: function(Rec, Rec): Rec
      end

      local rec_mt: metatable<Rec>
      rec_mt = {
         __call = function(self: Rec, s: string, n: number): string
            return tostring(self.x + n) .. s
         end,
         __add = function(a: Rec, b: Rec): Rec
            local res = setmetatable({} as Rec, rec_mt)
            res.x = a.x + b.x
            return res
         end
      }

      local r = setmetatable({ x = 10 } as Rec, rec_mt)
      local s = setmetatable({ x = 20 } as Rec, rec_mt)

      print((r + s).x)
      print(r("!!!", 34))
   ]]))

   it("can be used on a record prototype", util.check([[
      local record A
         value: number
         metamethod __call: function(A, number): A
         metamethod __add: function(A, A): A
      end
      local A_mt: metatable<A>
      A_mt = {
         __call = function(a: A, v: number): A
            return setmetatable({value = v} as A, A_mt)
         end,
         __add = function(a: A, b: A): A
            local res = setmetatable({} as A, A_mt)
            res.value = a.value + b.value
            return res
         end,
      }

      A.value = 10
      local c = A + A
      print(c.value)
   ]]))

   it("can be used via the second argument", util.check([[
      local type Rec = record
         x: number
         metamethod __add: function(number, Rec): Rec
      end

      local rec_mt: metatable<Rec>
      rec_mt = {
         __add = function(a: number, b: Rec): Rec
            local res = setmetatable({} as Rec, rec_mt)
            res.x = a + b.x
            return res
         end
      }

      local s = setmetatable({ y = 20 } as Rec, rec_mt)

      print((10 + s).x)
   ]]))

   it("binds self to the operand that declares the metamethod and preserves its type arguments", util.check([[
      local interface Left<T> is {T}
         metamethod __add: function(self, integer): self
         metamethod __unm: function(self): self
      end

      local interface Right<T> is {T}
         metamethod __add: function(integer, self): self
      end

      local record Owner
         left: Left<integer>
         right: Right<string>
      end

      function Owner:step(offset: integer): Left<integer>, Right<string>, Left<integer>
         return self.left + offset, offset + self.right, -self.left
      end
   ]]))

   it("preserves a nominal generic return type declared by an operator", util.check([[
      local interface Value<T> is {T}
         metamethod __add: function(Value<T>, integer): Value<T>
      end

      local function step(value: Value<string>): Value<string>
         return value + 1
      end
      return step
   ]]))

   it("preserves nominal type checking when resolving metamethods for operators", util.check_type_error([[
      local type Temperature = record
         n: number
         metamethod __add: function(t1: Temperature, t2: Temperature): Temperature
      end

      local type Date = record
         n: number
         metamethod __add: function(t1: Date, t2: Date): Date
      end

      local temp2: Temperature = { n = 45 }
      local birthday2 : Date = { n = 34 }

      setmetatable(temp2, {
         __add = function(t1: Temperature, t2: Temperature): Temperature
            return { n = t1.n + t2.n }
         end,
      })

      setmetatable(birthday2, {
         __add = function(t1: Date, t2: Date): Date
            return { n = t1.n + t2.n }
         end,
      })

      print((temp2 + birthday2).n)
   ]], {
      { y = 26, msg = "Date is not a Temperature" },
   }))
end)
