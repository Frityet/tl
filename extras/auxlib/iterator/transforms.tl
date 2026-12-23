--#pragma strict_nil on

local core = require("auxlib.iterator.core")
local type Cursor = core.Cursor
local type Callback = core.Callback
local record Transform end

local function map_item(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   return core.checked(s.fn(first, ...))
end

local function map_next(s: Cursor): any...
   return map_item(s, s.parent:next())
end

function Transform.map(parent: Cursor, fn: Callback): Cursor
   return core.new({next = map_next, width = 0, parent = parent, fn = fn})
end

local function filter_one(s: Cursor): any
   local parent, predicate = s.parent, s.fn
   while true do
      local a = parent:next()
      if rawequal(a, nil) then return core.finish(s) end
      if predicate(a) then return a end
   end
end

local function filter_pair(s: Cursor): any...
   local parent, predicate = s.parent, s.fn
   while true do
      local a, b = parent:next()
      if rawequal(a, nil) then return core.finish(s) end
      if predicate(a, b) then return a, b end
   end
end

-- Tail calls keep arbitrary returns (including trailing nils) in Lua's
-- argument slots, even when the predicate rejects a long run of items.
local function filter_item(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   if s.fn(first, ...) then return first, ... end
   return filter_item(s, s.parent:next())
end

local function filter_next(s: Cursor): any...
   return filter_item(s, s.parent:next())
end

function Transform.filter(parent: Cursor, predicate: Callback): Cursor
   local pull = parent.width == 1 and filter_one or parent.width == 2 and filter_pair or filter_next
   return core.new({next = pull, width = parent.width, parent = parent, fn = predicate})
end

local function keep_mapped(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return s:next() end
   return first, ...
end

local function try_map(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   return keep_mapped(s, s.fn(first, ...))
end

local function filter_map_next(s: Cursor): any...
   return try_map(s, s.parent:next())
end

function Transform.filter_map(parent: Cursor, fn: Callback): Cursor
   return core.new({next = filter_map_next, width = 0, parent = parent, fn = fn})
end

local function tap_item(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   s.fn(first, ...)
   return first, ...
end

local function tap_next(s: Cursor): any...
   return tap_item(s, s.parent:next())
end

function Transform.tap(parent: Cursor, fn: Callback): Cursor
   return core.new({next = tap_next, width = parent.width, parent = parent, fn = fn})
end

local function take_next(s: Cursor): any...
   if s.limit == 0 then return core.finish(s) end
   s.limit = s.limit - 1
   return s.parent:next()
end

function Transform.take(parent: Cursor, n: integer): Cursor
   core.size(n, 0)
   return core.new({next = take_next, width = parent.width, parent = parent, limit = n})
end

local function forward(s: Cursor): any...
   return s.parent:next()
end

local function drop_next(s: Cursor): any...
   while s.limit > 0 do
      if rawequal(s.parent:next(), nil) then return core.finish(s) end
      s.limit = s.limit - 1
   end
   s.next = forward
   return s.parent:next()
end

function Transform.drop(parent: Cursor, n: integer): Cursor
   core.size(n, 0)
   return core.new({next = drop_next, width = parent.width, parent = parent, limit = n})
end

local function take_if(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) or not s.fn(first, ...) then return core.finish(s) end
   return first, ...
end

local function take_while_next(s: Cursor): any...
   return take_if(s, s.parent:next())
end

function Transform.take_while(parent: Cursor, predicate: Callback): Cursor
   return core.new({next = take_while_next, width = parent.width, parent = parent, fn = predicate})
end

local function drop_if(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   if s.fn(first, ...) then return drop_if(s, s.parent:next()) end
   s.next = forward
   return first, ...
end

local function drop_while_next(s: Cursor): any...
   return drop_if(s, s.parent:next())
end

function Transform.drop_while(parent: Cursor, predicate: Callback): Cursor
   return core.new({next = drop_while_next, width = parent.width, parent = parent, fn = predicate})
end

local function keys_next(s: Cursor): any
   return (s.parent:next())
end

function Transform.keys(parent: Cursor): Cursor
   return core.new({next = keys_next, width = 1, parent = parent})
end

local function values_next(s: Cursor): any
   local k, v = s.parent:next()
   if rawequal(k, nil) then return core.finish(s) end
   return core.checked(v)
end

function Transform.values(parent: Cursor): Cursor
   return core.new({next = values_next, width = 1, parent = parent})
end

local function number_item(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   s.index = s.index + 1
   return s.index, first, ...
end

local function enumerate_next(s: Cursor): any...
   return number_item(s, s.parent:next())
end

function Transform.enumerate(parent: Cursor): Cursor
   local width = parent.width == 0 and 0 or parent.width + 1
   return core.new({next = enumerate_next, width = width, parent = parent, index = 0})
end

local function chain_item(s: Cursor, first: any, ...: any): any...
   if not rawequal(first, nil) then return first, ... end
   s.parent, s.next = s.other, forward
   return s.parent:next()
end

local function chain_next(s: Cursor): any...
   return chain_item(s, s.parent:next())
end

function Transform.chain(parent: Cursor, other: Cursor): Cursor
   -- Only built-in cursors carry width information. Foreign iterators need just next.
   local width = 0
   if getmetatable(parent) == getmetatable(other) and parent.width == other.width then
      width = parent.width
   end
   return core.new({next = chain_next, width = width, parent = parent, other = other})
end

local function zip_next(s: Cursor): any...
   local a = core.single(s.parent:next())
   if rawequal(a, nil) then return core.finish(s) end
   local b = core.single(s.other:next())
   if rawequal(b, nil) then return core.finish(s) end
   return core.checked(s.fn(a, b))
end

function Transform.zip_with(parent: Cursor, other: Cursor, fn: Callback): Cursor
   return core.new({next = zip_next, width = 0, parent = parent, other = other, fn = fn})
end

local function inner_item(s: Cursor, first: any, ...: any): any...
   if not rawequal(first, nil) then return first, ... end
   s.inner = nil
   return s:next()
end

local function open_inner(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   local inner = s.fn(first, ...) as Cursor
   s.inner = inner
   return inner_item(s, inner:next())
end

local function flat_next(s: Cursor): any...
   local inner = s.inner
   if inner then return inner_item(s, inner:next()) end
   return open_inner(s, s.parent:next())
end

function Transform.flat_map(parent: Cursor, fn: Callback): Cursor
   return core.new({next = flat_next, width = 0, parent = parent, fn = fn})
end

function Transform.distinct_by(parent: Cursor, key: Callback): Cursor
   local seen: {any:boolean} = {}
   return Transform.filter(parent, function(...: any): boolean
      local k = key(...)
      if seen[k] then return false end
      seen[k] = true
      return true
   end)
end

local function chunk_next(s: Cursor): any
   local first = core.single(s.parent:next())
   if rawequal(first, nil) then return core.finish(s) end
   local chunk: {any} = {first}
   for i = 2, s.limit do
      local v = core.single(s.parent:next())
      if rawequal(v, nil) then break end
      chunk[i] = v
   end
   return chunk
end

function Transform.chunks(parent: Cursor, n: integer): Cursor
   core.size(n, 1)
   return core.new({next = chunk_next, width = 1, parent = parent, limit = n})
end

core.filter_one = filter_one
core.filter_pair = filter_pair
core.map_next = map_next

return Transform
