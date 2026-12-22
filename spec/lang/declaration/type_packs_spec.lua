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

describe("type pack inference at call sites", function()
   it("infers a fresh argument list for each call, including empty lists", util.check([[
      local record Row<...Ts> end
      local record API
         row: function<...Ts>(Ts...): Row<Ts...>
      end
      local a: Row = API.row()
      local b: Row<integer> = API.row(1)
      local c: Row<string, boolean, integer> = API.row("x", false, 42)
      local d: Row = API.row()
      print(a, b, c, d)
   ]]))

   it("keeps fixed arguments separate from the inferred tail", util.check([[
      local record API
         tail: function<H, ...Ts>(H, Ts...): (Ts...)
      end
      API.tail(false)
      local a, b: integer, string = API.tail(true, 1, "ok")
      print(a, b)
   ]]))

   it("requires the fixed prefix even when the pack is empty", util.check_type_error([[
      local record API
         call: function<...Ts>(string, Ts...)
      end
      API.call()
   ]], {
      { y = 4, msg = "wrong number of arguments (given 0, expects at least 1)" },
   }))

   it("expands only the final multi-result expression", util.check([[
      local record API
         echo: function<...Ts>(Ts...): (Ts...)
      end
      local function pair(): (integer, string) return 1, "a" end
      local a, b, c: integer, integer, string = API.echo(pair(), API.echo(pair()))
      local d: integer = API.echo((pair()))
      print(a, b, c, d)
   ]]))

   it("keeps the receiver out of a method's pack", util.check([[
      local record API
         echo: function<...Ts>(self: API, Ts...): (Ts...)
      end
      API:echo()
      local i, s: integer, string = API:echo(1, "two")
      print(i, s)
   ]]))

   it("prefers a fixed overload and falls back to a pack for other calls", util.check([[
      local record API
         fn: function<...Ts>(Ts...): (Ts...)
         fn: function(boolean): string
      end
      local s: string = API.fn(true)
      local n: integer = API.fn(1)
      local a, b: integer, string = API.fn(1, "two")
      API.fn()
      print(s, n, a, b)
   ]]))

   it("checks constraints on every inferred argument and callback result", util.check_type_error([[
      local record API
         values: function<...Ts is number>(Ts...)
         results: function<...Ts is number>(function(): (Ts...))
      end
      API.values()
      API.values(1, 2.5)
      API.values(1, "bad", 2)
      API.results(function(): (integer, boolean) return 1, false end)
   ]], {
      { y = 7, msg = "does not satisfy number" },
      { y = 8, msg = "does not satisfy number" },
   }))

   it("checks repeated packs against the first nominal binding in both directions", util.check_type_error([[
      local record Row<...Ts> end
      local record API
         same: function<...Ts>(Row<Ts...>, Row<Ts...>)
      end
      local empty: Row
      local pair: Row<integer, string>
      API.same(empty, empty)
      API.same(pair, pair)
      API.same(empty, pair)
      API.same(pair, empty)
   ]], {
      { y = 9, msg = "different numbers of elements in type pack" },
      { y = 10, msg = "different numbers of elements in type pack" },
   }))

   it("checks length and position after a callback binds the pack", util.check_type_error([[
      local record API
         run: function<...Ts>(function(Ts...), Ts...)
      end
      local function pair(n: integer, s: string) print(n, s) end
      API.run(pair, 1, "x")
      API.run(pair)
      API.run(pair, 1)
      API.run(pair, 1, "x", false)
      API.run(pair, "x", 1)
   ]], {
      { y = 6, msg = "different numbers of elements in type pack" },
      { y = 7, msg = "different numbers of elements in type pack" },
      { y = 8, msg = "different numbers of elements in type pack" },
      { y = 9, msg = "expected integer" },
   }))

   it("maps a previously inferred pack over nullable arguments", util.check_type_error([[
      --#pragma strict_nil on
      local record Row<...Ts> end
      local record API
         take: function<...Ts>(Row<Ts...>, (Ts | nil)...)
      end
      local empty: Row
      local pair: Row<integer, string>
      API.take(empty)
      API.take(pair, nil, "ok")
      API.take(pair, 1, nil)
      API.take(pair, 1)
      API.take(pair, 1, false)
   ]], {
      { y = 11, msg = "different numbers of elements in type pack" },
      { y = 12, msg = "expected string" },
   }))

   it("uses a callback's return list to type the next callback", util.check([[
      local record API
         visit: function<...Ts>(function(): (Ts...), function(Ts...))
      end
      API.visit(|| -> do return 1, "x" end, |n, s| -> do print(n + 1, s:upper()) end)
      API.visit(|| -> do end, || -> do print("empty") end)
   ]]))

   it("types a leading callback from trailing values and calls", util.check([[
      local record API
         run: function<...Ts>(function(Ts...), Ts...)
      end
      local function pair(): (integer, string) return 1, "a" end
      API.run(|n, s| -> do print(n + 1, s:upper()) end, 1, "a")
      API.run(|n, s| -> do print(n + 1, s:upper()) end, pair())
      API.run(|| -> do print("empty") end)
   ]]))

   it("does not lose inferred callback parameters to any", util.check_type_error([[
      local record API
         run: function<...Ts>(function(Ts...), Ts...)
      end
      API.run(|n, s| -> do print(n:upper(), s) end, 1, "a")
   ]], {
      { y = 4, msg = "integer" },
   }))

   it("contextually types aliases with empty and wide packs", util.check([[
      local type Fn<R, ...Ts> = function(Ts...): R
      local empty: Fn<string> = || -> "empty"
      local wide: Fn<string, integer, boolean> = |n, ok| -> ok and tostring(n + 1) or ""
      print(empty(), wide(1, true))
   ]]))

   it("catches a bad operation on an expanded alias parameter", util.check_type_error([[
      local type Fn<...Ts> = function(Ts...): string
      local f: Fn<integer, boolean> = |n, ok| -> ok and n:upper() or ""
   ]], {
      { y = 2, msg = "integer" },
   }))

   it("preserves exact arity in a returned callback", util.check_type_error([[
      local record API
         capture: function<...Ts>(function(): (Ts...)): function(Ts...)
      end
      local empty = API.capture(function() end)
      local pair = API.capture(function(): (integer, string) return 1, "s" end)
      empty()
      pair(1, "x")
      empty(1)
      pair(1)
      pair(1, false)
   ]], {
      { y = 8, msg = "wrong number of arguments" },
      { y = 9, msg = "wrong number of arguments" },
      { y = 10, msg = "expected string" },
   }))
end)

describe("forwarding type packs", function()
   it("forwards a generic producer's results after a fixed prefix", util.check([[
      local function forward<...Ts>(f: function(): (Ts...)): (boolean, Ts...)
         return true, f()
      end
      local ok: boolean = forward(function() end)
      local b, n, s: boolean, integer, string = forward(function(): (integer, string) return 1, "x" end)
      print(ok, b, n, s)
   ]]))

   it("forwards a method's results through a generic call", util.check([[
      local record Row<...Ts>
         read: function(self: Row<Ts...>): (Ts...)
      end
      local record API
         echo: function<...Us>(Us...): (Us...)
      end
      local function forward<...Ts>(r: Row<Ts...>): (Ts...)
         return API.echo(r:read())
      end
      local row: Row<integer, string>
      local n, s: integer, string = forward(row)
      print(n, s)
   ]]))

   it("preserves heterogeneous varargs in a function declaration", util.check([[
      local function echo<...Ts>(...: Ts): (Ts...)
         return ...
      end
      echo()
      local n, s, b: integer, string, boolean = echo(1, "x", false)
      print(n, s, b)
   ]]))

   it("rejects truncating or replacing an unresolved pack", util.check_type_error([[
      local function truncated<...Ts>(f: function(): (Ts...)): (Ts...)
         return (f())
      end
      local function fixed<...Ts>(f: function(): (Ts...)): (Ts...)
         return 1
      end
      local function empty<...Ts>(f: function(): (Ts...)): (Ts...)
         return
      end
   ]], {
      { y = 2, msg = "expected a forwarded type pack" },
      { y = 5, msg = "expected a forwarded type pack" },
      { y = 8, msg = "expected a forwarded type pack" },
   }))
end)

describe("pack forwarding through nested calls", function()
   local prelude = [[
      local function echo<...Us>(...: Us): (Us...) return ... end
      local function single<T>(x: T): T return x end
   ]]

   it("preserves the whole pack in the final argument position", util.check(prelude .. [[
      local function forward<...Ts>(...: Ts): (boolean, Ts...)
         return echo(true, echo(...))
      end
      local ok: boolean = forward()
      local b, n, s: boolean, integer, string = forward(1, "a")
      print(ok, b, n, s)
   ]]))

   it("distinguishes ordinary homogeneous varargs from packs", util.check(prelude .. [[
      local function repeat_type<T>(...: T): (T...) return ... end
      local i, j: integer, integer = repeat_type(1, 2)
      local s, b: string, boolean = echo("x", true)
      print(i, j, s, b)
   ]]))

   it("allows truncation when the first type is known", util.check(prelude .. [[
      local function first<...Ts>(...: Ts): integer
         return (echo(1, ...))
      end
      print(first(), first("x", true))
   ]]))

   it("does not re-expand a scalar when it passes through a second call", util.check_type_error(prelude .. [[
      local function parens<...Ts>(...: Ts): (Ts...)
         return echo((...))
      end
      local function call<...Ts>(...: Ts): (Ts...)
         return echo((echo(...)))
      end
      local function stored<...Ts>(...: Ts): (Ts...)
         local x = ...
         return echo(x)
      end
      local function scalar<...Ts>(...: Ts): (Ts...)
         return echo(single(...))
      end
      local function nonfinal<...Ts>(...: Ts): (Ts...)
         return echo(..., false)
      end
   ]], {
      { y = 4, msg = "expected a forwarded type pack" },
      { y = 7, msg = "expected a forwarded type pack" },
      { y = 11, msg = "expected a forwarded type pack" },
      { y = 14, msg = "expected a forwarded type pack" },
      { y = 17, msg = "expected a forwarded type pack" },
   }))
end)
