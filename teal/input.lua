
local check = require("teal.check.check")

local parser = require("teal.parser")


local environment = require("teal.environment")



local input = {}


function input.check(env, filename, code)
   if env.loaded and env.loaded[filename] then
      return env.loaded[filename]
   end

   local ast, syntax_errors = parser.parse(code, filename)
   local program = ast

   if (not env.keep_going) and #syntax_errors > 0 then
      return environment.register_failed(env, filename, syntax_errors, program.macro_warnings)
   end

   return check.check(program, env, filename, syntax_errors)
end

return input
