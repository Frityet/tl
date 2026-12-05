--#pragma strict_nil on

local core = require("auxlib.iterator.core")
local type Cursor = core.Cursor
local type Callback = core.Callback
local record Sources end

local ipairs_step = (ipairs({} as {any})) as Callback
local next_key = next as Callback

local function table_next(s: Cursor): any...
   local k, v = next_key(s.state, s.control)
   if rawequal(k, nil) then return core.finish(s) end
   s.control = k
   return k, v
end

local function ipairs_next(s: Cursor): any...
   local i = s.index + 1
   local v = rawget(s.state as {any}, i)
   if rawequal(v, nil) then return core.finish(s) end
   s.index = i
   return i, v
end

local function save_control(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   s.control = first
   return first, ...
end

local function generic(s: Cursor): any...
   return save_control(s, s.fn(s.state, s.control))
end

local function pulled(s: Cursor, first: any, ...: any): any...
   if rawequal(first, nil) then return core.finish(s) end
   return first, ...
end

local function generator(s: Cursor): any...
   return pulled(s, s.fn())
end

function Sources.from(step: Callback, ...: any): Cursor
   if select("#", ...) == 0 then
      return core.new({next = generator, width = 0, fn = step})
   end
   local state, control = ...
   if step == next_key then
      return core.new({next = table_next, width = 2, state = state, control = control})
   elseif step == ipairs_step and control == 0 and type(state) == "table" then
      return core.new({next = ipairs_next, width = 2, state = state, index = 0})
   end
   return core.new({next = generic, width = 0, fn = step, state = state, control = control})
end

local function array_next(s: Cursor): any
   local i = s.index + 1
   local v = rawget(s.state as {any}, i)
   if rawequal(v, nil) then return core.finish(s) end
   s.index = i
   return v
end

function Sources.array(values: {any}): Cursor
   return core.new({next = array_next, width = 1, state = values, index = 0})
end

local function range_next(s: Cursor): any
   local n = s.index
   if (s.stride > 0 and n > s.limit) or (s.stride < 0 and n < s.limit) then
      return core.finish(s)
   end
   s.index = n + s.stride
   return n
end

function Sources.range(first: integer, last?: integer, step?: integer): Cursor
   local stride = step or 1
   if stride == 0 then error("iterator.range: step must be nonzero", 2) end
   local start = last == nil and 1 or first
   return core.new({next = range_next, width = 1, index = start, limit = last or first, stride = stride})
end

local function once_next(s: Cursor): any
   core.finish(s)
   return s.state
end

function Sources.once(value: any): Cursor
   core.checked(value)
   return core.new({next = once_next, width = 1, state = value})
end

function Sources.empty(): Cursor
   return core.new({next = core.finish, width = 1})
end

core.table_next = table_next
core.ipairs_next = ipairs_next
core.array_next = array_next
core.generator_next = generator

return Sources
