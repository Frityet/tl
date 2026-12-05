




local Core = { Cursor = {}, Options = {} }







































Core.methods = {}
local mt = { __index = Core.methods }

function Core.new(cursor)
   return setmetatable(cursor, mt)
end

local function exhausted(_)
   return nil
end

function Core.finish(cursor)
   cursor.next = exhausted
   return nil
end



local function advance(cursor)
   return cursor:next()
end

Core.methods.iter = function(cursor)
   return advance, cursor, nil
end

function Core.checked(first, ...)
   if rawequal(first, nil) then error("iterator: first result is nil (use filter_map to skip it)", 3) end
   return first, ...
end

function Core.single(first, ...)
   if not rawequal(first, nil) and select("#", ...) ~= 0 then
      error("iterator: expected one value; project the stream first", 3)
   end
   return first
end

function Core.size(n, minimum)
   if n < minimum or n % 1 ~= 0 then error("iterator: invalid item count", 3) end
end

return Core
