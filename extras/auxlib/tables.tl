--#pragma strict_nil on

local record Tables end

function Tables.new_instance<T>(init: T, ty: T): T
   return setmetatable(init as T, ty as metatable<T>) as T
end

return Tables
