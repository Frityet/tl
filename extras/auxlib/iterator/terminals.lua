

local core = require("auxlib.iterator.core")


local Terminal = {}
local ipairs_step = ipairs({})

function Terminal.first(s)
   return s:next()
end

local function find_item(s, predicate, first, ...)
   if rawequal(first, nil) then return nil end
   if predicate(first, ...) then return first, ... end
   return find_item(s, predicate, s:next())
end

function Terminal.find(s, predicate)
   if s.next == core.array_next then
      local t = s.state
      while s.next == core.array_next do
         local i = s.index + 1
         local v = rawget(t, i)
         if rawequal(v, nil) then break end
         s.index = i
         if predicate(v) then return v end
      end
      return core.finish(s)
   elseif s.width == 1 then
      while true do
         local a = s:next()
         if rawequal(a, nil) then return nil end
         if predicate(a) then return a end
      end
   elseif s.width == 2 then
      while true do
         local a, b = s:next()
         if rawequal(a, nil) then return nil end
         if predicate(a, b) then return a, b end
      end
   end
   return find_item(s, predicate, s:next())
end

function Terminal.any(s, predicate)
   return not rawequal(Terminal.find(s, predicate), nil)
end

local function all_item(predicate, first, ...)
   if rawequal(first, nil) then return nil end
   return not not predicate(first, ...)
end

function Terminal.all(s, predicate)
   while true do
      local matches = all_item(predicate, s:next())
      if matches == nil then return true end
      if not matches then return false end
   end
end

local function visit(fn, first, ...)
   if rawequal(first, nil) then return false end
   fn(first, ...)
   return true
end

function Terminal.each(s, fn)
   while visit(fn, s:next()) do end
end

function Terminal.count(s, predicate)
   local n = 0
   if predicate then
      while true do
         local matches = all_item(predicate, s:next())
         if matches == nil then break end
         if matches then n = n + 1 end
      end
   else
      while not rawequal(s:next(), nil) do n = n + 1 end
   end
   return n
end

local function reduce_item(fn, acc, first, ...)
   if rawequal(first, nil) then return false, acc end
   return true, fn(acc, first, ...)
end

function Terminal.reduce(s, seed, fn)
   local acc = seed
   while true do
      local more
      more, acc = reduce_item(fn, acc, s:next())
      if not more then return acc end
   end
end

local function projected(fn, first, ...)
   if rawequal(first, nil) then return nil end
   local value = fn(first, ...)
   if rawequal(value, nil) then error("iterator.sum: projection returned nil", 3) end
   return value
end

local function collect_value(total, out, first, ...)
   if rawequal(first, nil) then error("iterator: first result is nil (use filter_map to skip it)", 3) end
   if select("#", ...) ~= 0 then error("iterator: expected one value; project the stream first", 3) end
   if out then
      local i = (total) + 1
      out[i] = first
      return i
   end
   return total + (first)
end



local function collect_mapped_array(mapped, out)
   local source = mapped.parent
   local keep
   if source.next == core.filter_pair or source.next == core.filter_one then
      keep, source = source.fn, source.parent
   end
   local pull = source.next
   local indexed = pull == core.ipairs_next
   if not indexed and pull ~= core.array_next then return nil end

   local t, map = source.state, mapped.fn
   local total = 0
   while source.next == pull do
      local complete = true
      for i, v in ipairs_step, t, source.index do
         source.index = i
         if indexed then
            if not keep or keep(i, v) then total = collect_value(total, out, map(i, v)) end
         elseif not keep or keep(v) then
            total = collect_value(total, out, map(v))
         end
         if source.index ~= i or source.next ~= pull then
            complete = false
            break
         end
      end
      if complete then break end
   end
   core.finish(source)
   if keep then core.finish(mapped.parent) end
   core.finish(mapped)
   return total
end

local function collect_entries(view, project, out)
   local s = view
   local keep
   if s.next == core.filter_pair then keep, s = s.fn, s.parent end
   if s.next ~= core.table_next then return nil end
   local t, total = s.state, 0
   while s.next == core.table_next do
      local complete = true
      for k, v in next, t, s.control do
         s.control = k
         if not keep or keep(k, v) then
            if out then out[k] = v
            else total = total + ((project)(k, v)) end
         end
         if not rawequal(s.control, k) or s.next ~= core.table_next then
            complete = false
            break
         end
      end
      if complete then core.finish(s) end
   end
   if keep then core.finish(view) end
   return total
end

function Terminal.sum(s, project)
   local total = 0
   if project and (s.next == core.table_next or s.next == core.filter_pair) then
      local result = collect_entries(s, project)
      if result ~= nil then return result end
   end
   if not project then
      if s.next == core.map_next then
         local result = collect_mapped_array(s)
         if result ~= nil then return result end
      elseif s.next == core.array_next then
         local t = s.state
         while s.next == core.array_next do
            local complete = true
            for i, n in ipairs_step, t, s.index do
               s.index = i
               total = total + (n)
               if s.index ~= i or s.next ~= core.array_next then
                  complete = false
                  break
               end
            end
            if complete then core.finish(s) end
         end
         return total
      elseif s.next == core.generator_next then
         while s.next == core.generator_next do
            local n = core.single(s.fn())
            if rawequal(n, nil) then break end
            total = total + (n)
         end
         core.finish(s)
         return total
      end
   end
   if project then
      while true do
         local n = projected(project, s:next())
         if n == nil then return total end
         total = total + n
      end
   elseif s.width == 1 then
      while true do
         local n = s:next()
         if rawequal(n, nil) then return total end
         total = total + (n)
      end
   else
      while true do
         local n = core.single(s:next())
         if rawequal(n, nil) then return total end
         total = total + (n)
      end
   end
end

function Terminal.to_array(s)
   local out = {}
   if s.next == core.map_next and collect_mapped_array(s, out) ~= nil then return out end
   local i = 0
   while true do
      local value = core.single(s:next())
      if rawequal(value, nil) then return out end
      i = i + 1
      out[i] = value
   end
end

local function pair(k, ...)
   if not rawequal(k, nil) and select("#", ...) ~= 1 then error("iterator.to_map: expected a key/value pair", 3) end
   return k, (...)
end

function Terminal.to_map(s)
   local out = {}
   if (s.next == core.table_next or s.next == core.filter_pair) and collect_entries(s, nil, out) ~= nil then
      return out
   end
   if s.width ~= 0 and s.width ~= 2 then error("iterator.to_map: expected a key/value pair", 2) end
   while true do
      local k, v = pair(s:next())
      if rawequal(k, nil) then return out end
      out[k] = v
   end
end

function Terminal.group_by(s, key)
   local groups = {}
   while true do
      local v = core.single(s:next())
      if rawequal(v, nil) then return groups end
      local k = key(v)
      local group = groups[k]
      if not group then
         group = {}
         groups[k] = group
      end
      group[#group + 1] = v
   end
end

return Terminal
