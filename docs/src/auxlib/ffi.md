# C bindings with `auxlib.ffi`

`ffi!` generates typed bindings for a native library and loads it through
LuaJIT FFI at run time. Pass one local record marked `is CLib`. Its `where`
clause lists library names to try in order. Declare functions and exported
variables as fields on that record.

````teal
local bindings = require("auxlib.ffi")
local macro ffi! = bindings.ffi!

ffi!(
   local record C is CLib where lib == "c" or lib == "System"
      puts: function(CString): int
   end
)

C.puts("Hello from Teal")
````

Declare a nested `record ... is CStruct` for each C struct. Match the C
field order and types. Function declarations take a fixed list of required
parameters and return at most one value. Use `void` for no return value or
as the target of a pointer.

| C declaration type | Teal representation |
| --- | --- |
| `char`, `schar`, `uchar`, `short`, `ushort`, `int`, `uint`, and fixed-width integers up to 32 bits | `integer` |
| `long`, `ulong`, `size_t`, `ptrdiff_t` | `integer \| userdata` |
| `longlong`, `ulonglong`, `int64_t`, `uint64_t` | `userdata` for fields and results. Parameters also accept `integer`. |
| `float`, `double` | `number` |
| `bool` | `boolean` |
| `ptr<T>` | `userdata` for fields and results. Parameters accept `userdata` or `nil`. |
| `CString`, `ptr<const<char>>` | `userdata` for fields and results. Parameters also accept Lua strings. |
| A declared `CStruct` name | The typed userdata record for that struct. |

Use `const<T>` to qualify a C type. `bindings.string(pointer, length?)`
copies readable bytes from a character buffer into a Lua string. Omit the
length to read through the first NUL byte.

The library must export the names declared by the record.

## Native records

Use `<ffi.cstruct!>` on a non-generic local record. Field order and C
scalar spellings determine the native layout. `integer` maps to
`int32_t`, `number` to `double`, and `boolean` to `bool`. Wide integer
fields such as `size_t` accept Lua integers and may read back as cdata.
Pointer and array indices start at zero.

````teal
local ffi = require("auxlib.ffi")

local record Slice<ffi.cstruct!>
   length: size_t
   buffer: ptr<const<uint8_t>>
end

local bytes = ffi.new("uint8_t[?]", 4)
local slice = Slice(4, bytes)
local named = Slice { length = 4, buffer = bytes }
````

When there is no `__new` declaration, constructor arguments are forwarded
directly to LuaJIT. Use `Slice.ctype` to work with the native type directly.
Each execution of the declaration registers a private C struct tag.
Declare reusable types at module scope.

Pointer fields follow LuaJIT lifetime rules. Keep the owner alive while
using any pointer into it. LuaJIT enforces pointer constness when writing
through a pointer to const data.

A flexible array must be the last field. Its layout uses LuaJIT's `[?]`
syntax. Declare `metamethod __new` if the record should decide the
allocation size from its public arguments. LuaJIT passes the native ctype
as the first explicit argument to the colon method. Use `ffi.new` inside
the method to allocate storage and bypass `__new`.

````teal
local record Buffer<ffi.cstruct!>
   length: size_t
   data: ffi.FlexibleArrayMember<uint8_t>
   metamethod __new: function(ffi.CType, {integer}): self
end

function Buffer:__new(ty: ffi.CType, bytes: {integer}): self
   return ffi.new(ty, #bytes, { length = #bytes, data = bytes })
end

local buffer = Buffer { 10, 20, 30 }
````
