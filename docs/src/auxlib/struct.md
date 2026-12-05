# Checked records with `auxlib.struct`

Import the `struct` prefix operator to declare a typed record with
constructors, defaults, and property checks.

````teal
local structs = require("auxlib.struct")
local macro (struct)! = structs.(struct)!

struct Counter {
   constructor(auto);
   value: integer = property {
      default = 1;
      invariant = self -> self._value > 0;
      get = self -> self._value * 10;
   };
}

local counter = Counter:create()
counter.value = 3
print(counter.value) -- 30
````

## Construction

Give each field a type and a default, or declare it with `property { required }`. Use
`Name:from { ... }` to construct from named values. The generated `Name.Init`
record types those values. Defaults are evaluated for each new instance.

`constructor(auto)` adds `Name:create(...)`. Pass required fields first and
defaulted fields second, in declaration order within each group. An omitted
or `nil` argument uses the default for that field. For a custom constructor,
call `self:from { ... }` from a method you define on the record.

## Properties and checks

Use `property { default = value, ... }` for a default with hooks. Use
`property { required, ... }` for a required constructor input. A property
with only a getter, such as `remaining: integer = property { get = self -> self.finish - self.offset }`,
is read-only and takes no constructor input.

| Option | Behavior |
| --- | --- |
| `get` | Receive the instance and return the public value. |
| `set` | Receive the instance and new value. For example, `set = \|self, n\| -> do self._value = math.abs(n) end`. |
| `invariant` | Receive the instance after setter normalization. Return `true` to accept the values. |
| `message` | Supply the error text for a failed field invariant. |
| `readonly` | Prevent writes to the field after construction when set to `true`. |

For a stored property named `value`, `self._value` reads and writes its raw
backing slot directly. Computed properties have no backing slot. Construction
initializes all slots, runs setters in declaration order, then checks the
invariants. A failed public assignment restores the previous backing values.

Use `invariant (x -> x.minimum <= x.maximum)` in the struct body to check
the entire instance after construction and before a field write commits.
Call `instance:validate()` to rerun the checks. A write inside a table-valued
property bypasses that property's setter.

Use `implements(Interface, OtherInterface)` to declare interface conformance.
Define the methods after the struct declaration.
