--#pragma strict_nil on

-- A cursor stores a shared pull function and that function's state. Width is
-- known only when the source guarantees it. Zero means arbitrary Lua returns.
-- Use rawequal for EOF: a LuaJIT null pointer is a valid generic-for item.
local record Core
   type Callback = function(any...): any...
   record Cursor
      next: function(self: Cursor): any...
      width: integer
      parent: Cursor
      other: Cursor
      fn: Callback
      state: any
      control: any
      index: integer
      limit: integer
      stride: integer
      inner: Cursor | nil
   end
   -- Each pull function owns the fields it initializes at construction.
   record Options
      next: function(self: Cursor): any...
      width: integer
      parent: Cursor | nil
      other: Cursor | nil
      fn: Callback | nil
      state: any
      control: any
      index: integer | nil
      limit: integer | nil
      stride: integer | nil
   end
   -- Identity of the shared pull functions used by specialized terminal loops.
   array_next: function(Cursor): any...
   ipairs_next: function(Cursor): any...
   table_next: function(Cursor): any...
   generator_next: function(Cursor): any...
   filter_one: function(Cursor): any...
   filter_pair: function(Cursor): any...
   map_next: function(Cursor): any...
   methods: {string: any}
end

local type Cursor = Core.Cursor
Core.methods = {}
local mt = { __index = Core.methods } as metatable<Cursor>

function Core.new(cursor: Core.Options): Cursor
   return setmetatable(cursor as Cursor, mt)
end

local function exhausted(_: Cursor): any...
   return nil
end

function Core.finish(cursor: Cursor): any...
   cursor.next = exhausted
   return nil
end

-- Fetch the current pull function on every call. Another consumer may have
-- exhausted or advanced this cursor since the for loop started.
local function advance(cursor: Cursor): any...
   return cursor:next()
end

Core.methods.iter = function(cursor: Cursor): (function(Cursor): any..., Cursor, nil)
   return advance, cursor, nil
end

function Core.checked(first: any, ...: any): any...
   if rawequal(first, nil) then error("iterator: first result is nil (use filter_map to skip it)", 3) end
   return first, ...
end

function Core.single(first: any, ...: any): any
   if not rawequal(first, nil) and select("#", ...) ~= 0 then
      error("iterator: expected one value; project the stream first", 3)
   end
   return first
end

function Core.size(n: integer, minimum: integer)
   if n < minimum or n % 1 ~= 0 then error("iterator: invalid item count", 3) end
end

return Core
