

local core = require("auxlib.iterator.core")
local sources = require("auxlib.iterator.sources")
local transforms = require("auxlib.iterator.transforms")
local terminals = require("auxlib.iterator.terminals")























































for name, method in pairs(transforms) do core.methods[name] = method end
for name, method in pairs(terminals) do core.methods[name] = method end
return sources
