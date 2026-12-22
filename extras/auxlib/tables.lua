

local Tables = {}

function Tables.new_instance(init, ty)
   return setmetatable(init, ty)
end

return Tables
