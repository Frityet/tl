## Generics

Teal supports a simple form of generics that is useful enough for dealing
collections and algorithms that operate over abstract data types.

You can use type variables wherever a type is used, and you can declare them
in both functions and records. Here's an example of a generic function:

````lua
local function keys<K,V>(xs: {K:V}):{K}
   local ks = {}
   for k, v in pairs(xs) do
      table.insert(ks, k)
   end
   return ks
end

local s = keys({ a = 1, b = 2 }) -- s is {string}
````

we declare the type variables in angle brackets and use them as types. Generic
records are declared and used like this:

````lua
local type Tree = record<X>
   {Tree<X>}
   item: X
end

local t: Tree<number> = {
   item = 1,
   { item = 2 },
   { item = 3, { item = 4 } },
}
````

A type variable can be constrained by an interface, using `is`:

````lua
local function largest_shape<S is Shape>(shapes: {S}): S
   local max = 0
   local largest: S
   for _, s in ipairs(shapes) do
      if s.area >= max then
         max = s.area
         largest = s
      end
   end
   return largest
end
````

The benefit of doing this instead of `largest_shape(shapes: {Shape}): Shape`
is that, if you call this function passing, say, an array `{Circle}`
(assuming that `record Circle is Shape`, Teal will infer `S` to `Circle`,
and that will be the type of the return value, while still allowing you
to use the specifics of the `Shape` interface within the implementation of
`largest_shape`.

Keep in mind though, the type variables are inferred upon their first match,
so, especially when using constraints, that might demand [additional
care](type_variables.md).

### Variadic type parameters

Declare a type pack with `...Name` as the final type parameter. A pack holds an
ordered list of zero or more types. Each entry can have a different type.
Use `Name...` to expand the pack in a function signature, a tuple, or another
type's argument list.

````teal
local type Fn<T, ...TArgs> = function(TArgs...): T
local type Tup<...Ts> = {Ts...}
local type WithName<...Ts> = Tup<string, Ts...>

local render: Fn<string, integer, boolean>
local pair: Tup<integer, string> = {42, "answer"}
local named: WithName<integer> = {"count", 42}
local empty: Tup = {}
local zero_args: Fn<integer>
````

Leave out the pack's arguments to use an empty pack. You can constrain its
entries with `...Ts is Interface`. The constraint applies to each entry.

In a function declaration, use `...: Ts` to accept a pack of arguments and
`(Ts...)` to return them. Each call infers a fresh pack. As in Lua, only the
last expression in an argument or return list can contribute multiple values.

````teal
local function echo<...Ts>(...: Ts): (Ts...)
   return ...
end

echo()
local count, name, active: integer, string, boolean = echo(42, "answer", true)
````

Put `, ...` after a tuple entry to repeat a type pattern once per member of
the pack. Use one pack per expansion. Every occurrence of its name in the
pattern uses the same member.

````teal
local type FnTup<...Ts> = {function(): Ts, ...}

local readers: FnTup<integer, string> = {
   function(): integer return 42 end,
   function(): string return "answer" end,
}
local count: integer = readers[1]()
local name: string = readers[2]()
````
