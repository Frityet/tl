local util = require("spec.util")

describe("variadic type parameters", function()
   it("expands function arguments and returns and keeps their order", util.check([[
      local type Fn<T, ...TArgs> = function(TArgs...): T
      local type Results<...Ts> = function(): (Ts...)
      local f: Fn<string, integer, boolean> = function(n: integer, ok: boolean): string
         return ok and tostring(n) or ""
      end
      local zero: Fn<integer> = function(): integer return 0 end
      local values: Results<integer, string> = function(): (integer, string) return 1, "ok" end
      local n, s: integer, string = values()
      print(f(n, true), zero(), s)
   ]]))

   it("expands empty, single, and mixed tuples and forwards packs", util.check([[
      local type Tuple<...Ts> = {Ts...}
      local type Prefix<...Us> = Tuple<string, Us...>
      local type Envelope<T> = {T}
      local type Wrapped<...Us> = {Envelope<Us>, ...}
      local none: Tuple = {}
      local one: Tuple<integer> = {42}
      local many: Tuple<integer, string> = {42, "ok"}
      local prefixed: Prefix<boolean, integer> = {"ok", true, 42}
      local wrapped: Wrapped<integer, string> = {{42}, {"ok"}}
      local n: integer = one[1]
      local s: string = many[2]
      local ok: boolean = prefixed[2]
      local w: string = wrapped[2][1]
      print(#none, n, s, ok, w)
   ]]))

   it("infers empty and heterogeneous tails from functions and nominal arguments", util.check([[
      local record Row<Head, ...Tail>
         visit: function(self: Row<Head, Tail...>, function(Head, Tail...))
      end
      local record API
         row: function<H, ...Ts>(function(): (H, Ts...)): Row<H, Ts...>
         copy: function<H, ...Ts>(Row<H, Ts...>): Row<H, Ts...>
      end
      local one = API.row(function(): integer return 1 end)
      one:visit(function(a: integer) print(a) end)
      local many = API.copy(API.row(function(): (boolean, string, integer) return false, "x", 1 end))
      many:visit(function(a: boolean, b: string, c: integer) print(a, b, c) end)
   ]]))

   it("keeps the inferred number and types of pack entries", util.check_type_error([[
      local type Row<...Ts> = record end
      local record API
         row: function<...Ts>(function(): (Ts...)): Row<Ts...>
      end
      local row = API.row(function(): (integer, string) return 1, "x" end)
      local wrong: Row<integer> = row
      local swapped: Row<string, integer> = row
   ]], {
      { y = 6, msg = "different numbers of type arguments" },
      { y = 7, msg = "expected string" },
   }))

   it("checks each function in a mapped tuple against the matching pack element", util.check([[
      local type FnTup<...Ts> = {function(): Ts, ...}
      local functions: FnTup<integer, string> = {
         function(): integer return 42 end,
         function(): string return "ok" end,
      }
      local n: integer = functions[1]()
      local s: string = functions[2]()
      print(n, s)
   ]]))

   it("rejects wrong arity and elements after expansion", util.check_type_error([[
      local type Fn<T, ...TArgs> = function(TArgs...): T
      local type Tup<...Ts> = {Ts...}
      local f: Fn<string, integer, boolean>
      print(f(42))
      print(f(true, 42))
      local bad: Tup<integer, string> = {42, false}
      print(bad)
   ]], {
      { y = 4, msg = "wrong number of arguments (given 1, expects 2)" },
      { y = 5, msg = "argument 1: got boolean true, expected integer" },
      { y = 6, msg = "at index 2: got boolean false, expected string" },
   }))

   it("checks a pack constraint for each element", util.check_type_error([[
      local interface Named
         name: string
      end
      local record Person is Named
      end
      local type Tup<...Ts is Named> = {Ts...}
      local ok: Tup<Person, Person> = {{name = "a"}, {name = "b"}}
      local bad: Tup<Person, integer>
      print(ok, bad)
   ]], {
      { y = 8, msg = "Type pack argument does not satisfy Named." },
   }))

   it("requires a pack expansion and a final pack parameter", function()
      util.check_type_error([[
         local type Bad<...Ts> = {Ts}
      ]], {
         { msg = "Expand type pack 'Ts' in a type list." },
      })()
      util.check_syntax_error([[
         local type Bad<...Ts, T> = {Ts..., T}
      ]], {
         { msg = "Put the type pack last in the type parameter list." },
      })()
   end)
end)
