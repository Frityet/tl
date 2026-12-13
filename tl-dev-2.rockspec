rockspec_format = "3.0"
package = "tl"
version = "dev-2"
source = {
   url = "git+https://github.com/teal-language/tl"
}
description = {
   summary = "Teal, a typed dialect of Lua",
   homepage = "https://github.com/teal-language/tl",
   license = "MIT",
}
dependencies = {
   -- Supply standard-library functions that LuaJIT does not include.
   "compat53 >= 0.11",

   -- needed for the CLI tool
   "argparse",
   "luafilesystem",
}
test_dependencies = {
   "dkjson",
}
build = {
   modules = {
      -- Ship the compiled Lua module `tl` for API compatibility:
      tl = "tl.lua",

      -- Ship the compiled Lua modules from the `teal` namespace for runtime use:
      --[[ Generated via
           find teal -name '*.tl' | sort | awk '!/^teal\/default\//{
             module = $0
             path = $0
             gsub("(\\.d)?\\.tl$", ".lua", path)
             gsub("\\.tl$", "", module)
             gsub("\\.d$", "", module)
             gsub("/", ".", module)
             print "[\"" module "\"] = \"" path "\","
           }'
      ]]
      ["teal.api.v1"] = "teal/api/v1.lua",
      ["teal.api.v2"] = "teal/api/v2.lua",
      ["teal.asm"] = "teal/asm.lua",
      ["teal.inline_asm"] = "teal/inline_asm.lua",
      ["teal.ast"] = "teal/ast.lua",
      ["teal.attributes"] = "teal/attributes.lua",
      ["teal.block"] = "teal/block.lua",
      ["teal.check.check"] = "teal/check/check.lua",
      ["teal.check.context"] = "teal/check/context.lua",
      ["teal.check.node_checker"] = "teal/check/node_checker.lua",
      ["teal.check.relations"] = "teal/check/relations.lua",
      ["teal.check.require_file"] = "teal/check/require_file.lua",
      ["teal.check.special_functions"] = "teal/check/special_functions.lua",
      ["teal.check.type_checker"] = "teal/check/type_checker.lua",
      ["teal.check.visitors"] = "teal/check/visitors.lua",
      ["teal.debug"] = "teal/debug.lua",
      ["teal.diagnostics.ffi_namespaces"] = "teal/diagnostics/ffi_namespaces.lua",
      ["teal.diagnostics.lua"] = "teal/diagnostics/lua.lua",
      ["teal.diagnostics.luajit"] = "teal/diagnostics/luajit.lua",
      ["teal.diagnostics.luajit_ffi"] = "teal/diagnostics/luajit_ffi.lua",
      ["teal.diagnostics.luajit_loops"] = "teal/diagnostics/luajit_loops.lua",
      ["teal.diagnostics.model"] = "teal/diagnostics/model.lua",
      ["teal.diagnostics.registry"] = "teal/diagnostics/registry.lua",
      ["teal.diagnostics.runner"] = "teal/diagnostics/runner.lua",
      ["teal.diagnostics.teal"] = "teal/diagnostics/teal.lua",
      ["teal.diagnostics.type_errors"] = "teal/diagnostics/type_errors.lua",
      ["teal.environment"] = "teal/environment.lua",
      ["teal.errors"] = "teal/errors.lua",
      ["teal.facts"] = "teal/facts.lua",
      ["teal.gen.lua_compat"] = "teal/gen/lua_compat.lua",
      ["teal.gen.lua_generator"] = "teal/gen/lua_generator.lua",
      ["teal.gen.targets"] = "teal/gen/targets.lua",
      ["teal.init"] = "teal/init.lua",
      ["teal.input"] = "teal/input.lua",
      ["teal.lexer"] = "teal/lexer.lua",
      ["teal.loader"] = "teal/loader.lua",
      ["teal.macro_eval"] = "teal/macro_eval.lua",
      ["teal.interpolation"] = "teal/interpolation.lua",
      ["teal.macroexps"] = "teal/macroexps.lua",
      ["teal.metamethods"] = "teal/metamethods.lua",
      ["teal.package_loader"] = "teal/package_loader.lua",
      ["teal.parser"] = "teal/parser.lua",
      ["teal.precompiled.default_env"] = "teal/precompiled/default_env.lua",
      ["teal.reader"] = "teal/reader.lua",
      ["teal.traversal"] = "teal/traversal.lua",
      ["teal.type_errors"] = "teal/type_errors.lua",
      ["teal.type_reporter"] = "teal/type_reporter.lua",
      ["teal.types"] = "teal/types.lua",
      ["teal.reflection"] = "teal/reflection.lua",
      ["teal.util"] = "teal/util.lua",
      ["teal.variables"] = "teal/variables.lua",


      -- Ship the compiled Lua modules from the `tlcli` namespace for the `tl` program:
      ["tlcli.commands.dump_blocks"] = "tlcli/commands/dump_blocks.lua",
      ["tlcli.commands.lsp"] = "tlcli/commands/lsp.lua",
      ["tlcli.commands.warnings"] = "tlcli/commands/warnings.lua",
      ["tlcli.commands.types"] = "tlcli/commands/types.lua",
      ["tlcli.commands.gen"] = "tlcli/commands/gen.lua",
      ["tlcli.commands.check"] = "tlcli/commands/check.lua",
      ["tlcli.commands.run"] = "tlcli/commands/run.lua",
      ["tlcli.report"] = "tlcli/report.lua",
      ["tlcli.driver"] = "tlcli/driver.lua",
      ["tlcli.configuration"] = "tlcli/configuration.lua",
      ["tlcli.main"] = "tlcli/main.lua",
      ["tlcli.common"] = "tlcli/common.lua",
   },
   install = {
      bin = {
         -- Ship the `tl` CLI program:
         "tl"
      },

      lua = {
         -- Ship the `tl` Teal module for API compatibility:
         "tl.tl",
         ["ffi"] = "ffi.d.tl",
         ["jit"] = "jit.d.tl",

         -- Ship the Teal modules in the `teal` namespace for requiring the Teal API:
         --[[ Generated via
              find teal -name '*.tl' | sort | awk '{
                path = $0
                gsub("\\.tl$", "")
                gsub("/", ".")
                gsub("\\.d$", "")
                print "[\"" $0 "\"] = \"" path "\","
              }'
         ]]
         ["teal.api.v1"] = "teal/api/v1.tl",
         ["teal.api.v2"] = "teal/api/v2.tl",
         ["teal.asm"] = "teal/asm.tl",
         ["teal.inline_asm"] = "teal/inline_asm.tl",
         ["teal.ast"] = "teal/ast.tl",
         ["teal.attributes"] = "teal/attributes.tl",
         ["teal.block"] = "teal/block.tl",
         ["teal.check.check"] = "teal/check/check.tl",
         ["teal.check.context"] = "teal/check/context.tl",
         ["teal.check.node_checker"] = "teal/check/node_checker.tl",
         ["teal.check.relations"] = "teal/check/relations.tl",
         ["teal.check.require_file"] = "teal/check/require_file.tl",
         ["teal.check.special_functions"] = "teal/check/special_functions.tl",
         ["teal.check.type_checker"] = "teal/check/type_checker.tl",
         ["teal.check.visitors"] = "teal/check/visitors.tl",
         ["teal.debug"] = "teal/debug.tl",
         ["teal.diagnostics.lua"] = "teal/diagnostics/lua.tl",
         ["teal.diagnostics.luajit"] = "teal/diagnostics/luajit.tl",
         ["teal.diagnostics.luajit_ffi"] = "teal/diagnostics/luajit_ffi.tl",
         ["teal.diagnostics.luajit_loops"] = "teal/diagnostics/luajit_loops.tl",
         ["teal.diagnostics.model"] = "teal/diagnostics/model.tl",
         ["teal.diagnostics.registry"] = "teal/diagnostics/registry.tl",
         ["teal.diagnostics.runner"] = "teal/diagnostics/runner.tl",
         ["teal.diagnostics.teal"] = "teal/diagnostics/teal.tl",
         ["teal.diagnostics.type_errors"] = "teal/diagnostics/type_errors.tl",
         ["teal.default.prelude"] = "teal/default/prelude.d.tl",
         ["teal.default.stdlib"] = "teal/default/stdlib.d.tl",
         ["teal.diagnostics.ffi_namespaces"] = "teal/diagnostics/ffi_namespaces.tl",
         ["teal.environment"] = "teal/environment.tl",
         ["teal.errors"] = "teal/errors.tl",
         ["teal.facts"] = "teal/facts.tl",
         ["teal.gen.lua_compat"] = "teal/gen/lua_compat.tl",
         ["teal.gen.lua_generator"] = "teal/gen/lua_generator.tl",
         ["teal.gen.targets"] = "teal/gen/targets.tl",
         ["teal.init"] = "teal/init.tl",
         ["teal.input"] = "teal/input.tl",
         ["teal.lexer"] = "teal/lexer.tl",
         ["teal.loader"] = "teal/loader.tl",
         ["teal.macro_eval"] = "teal/macro_eval.tl",
         ["teal.interpolation"] = "teal/interpolation.tl",
         ["teal.macroexps"] = "teal/macroexps.tl",
         ["teal.metamethods"] = "teal/metamethods.tl",
         ["teal.package_loader"] = "teal/package_loader.tl",
         ["teal.parser"] = "teal/parser.tl",
         ["teal.precompiled.default_env"] = "teal/precompiled/default_env.d.tl",
         ["teal.reader"] = "teal/reader.tl",
         ["teal.traversal"] = "teal/traversal.tl",
         ["teal.type_errors"] = "teal/type_errors.tl",
         ["teal.type_reporter"] = "teal/type_reporter.tl",
         ["teal.types"] = "teal/types.tl",
         ["teal.reflection"] = "teal/reflection.tl",
         ["teal.util"] = "teal/util.tl",
         ["teal.variables"] = "teal/variables.tl",
      }
   },
}
