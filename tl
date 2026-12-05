#!/usr/bin/env luajit

assert(jit and jit.version_num >= 20100, "Teal requires LuaJIT 2.1 or later")

-- Search for development modules in the script directory first.
do
   local version = _VERSION:match("%d+%.%d+")
   local script_path = debug.getinfo(1, "S").source:match("^@?(.*[/\\])") or "."
   local save_package_path = package.path
   local save_package_cpath = package.cpath
   local rocks_version = "./lua_modules/"
   package.path =
      script_path .. "/?.lua;" .. script_path .. "/?/init.lua;" ..
      script_path .. "/extras/?.lua;" .. script_path .. "/extras/?/init.lua;" ..
      rocks_version .. "share/lua/" .. version .. "/?.lua;" ..
      rocks_version .. "share/lua/" .. version .. "/?/init.lua;" .. save_package_path
   package.cpath = rocks_version .. "lib/lua/" .. version .. "/?.so;" .. save_package_cpath

   pcall(require, "luarocks.loader")

   -- Make the public API available to programs that use tl run.
   require("teal")

   require("tlcli.main")({...})

   -- Restore the initial search paths.
   package.path = save_package_path
   package.cpath = save_package_cpath
end
