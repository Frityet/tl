--#pragma strict_nil off
local check = require("teal.check.check")

local parser = require("teal.parser")
local type Node = parser.Node

local type environment = require("teal.environment")
local type Env = environment.Env
local type Result = environment.Result

local record input
end

function input.check(env: Env, filename: string, code: string): Result
   if env.loaded and env.loaded[filename] then
      return env.loaded[filename]
   end

   local ast, syntax_errors = parser.parse(code, filename)
   local program = ast as Node

   if (not env.keep_going) and #syntax_errors > 0 then
      return environment.register_failed(env, filename, syntax_errors, program.macro_warnings)
   end

   return check.check(program, env, filename, syntax_errors)
end

return input
