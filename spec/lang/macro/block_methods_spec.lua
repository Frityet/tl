local tl = require('teal.api.v2')
local util = require('spec.util')

local function compile(source)
   local filename = 'block-methods.tl'
   local ast, errors = tl.parse(source, filename)
   assert.same({}, errors)
   local result = tl.check(ast, filename, {gen_target = '5.1', gen_compat = 'off'})
   assert.same({}, result.type_errors)
   return assert(loadstring(tl.generate(result.ast, '5.1')))
end

describe('block methods', function()
   it('converts Lua values to literal blocks in the macro sandbox', function()
      local run = compile([=[
         local macro text!()
            local str = to_block('a\0\n"\\')
            assert(str.kind == 'string')
            return str
         end
         local macro integer!()
            local n = to_block(9007199254740991)
            assert(n.kind == 'integer')
            return n
         end
         local macro number!()
            local n = to_block(0.10000000000000002)
            assert(n.kind == 'number')
            return n
         end
         local macro truth!() return to_block(true) end
         local macro absent!() return to_block(nil) end
         return text!(), integer!(), number!(), truth!(), absent!()
      ]=])
      assert.same({'a\0\n"\\', 9007199254740991, 0.10000000000000002, true}, {run()})
      assert.equals(5, select('#', run()))
   end)

   it('preserves explicit table keys and nested values', function()
      local run = compile([=[
         local macro data!()
            return to_block({
               "first", [4] = "fourth",
               flags = {true, false},
               numbers = {[-3] = "negative", [2.5] = "fraction"},
               empty = {},
            })
         end
         local macro boolean_keys!()
            return to_block({[false] = true, [true] = false})
         end
         local flags: {boolean: boolean} = boolean_keys!()
         return data!(), flags
      ]=])
      local data, flags = run()
      assert.same({
         'first', [4] = 'fourth',
         flags = {true, false},
         numbers = {[-3] = 'negative', [2.5] = 'fraction'},
         empty = {},
      }, data)
      assert.same({[false] = true, [true] = false}, flags)
   end)

   it('keeps numeric values grouped when spliced into operators', function()
      local run = compile([=[
         local macro squared!()
            local n = to_block(-3)
            return `$n ^ 2`
         end
         local macro special!()
            return to_block({math.huge, -math.huge, 0 / 0, -1 / math.huge})
         end
         return squared!(), special!()
      ]=])
      local square, special = run()
      assert.equals(9, square)
      assert.equals(math.huge, special[1])
      assert.equals(-math.huge, special[2])
      assert.is_true(special[3] ~= special[3])
      assert.equals(-math.huge, 1 / special[4])
   end)

   it('reports a macro error for cyclic tables', function()
      local _, errors = tl.parse([[
         local macro cyclic!()
            local value = {}
            value.self = value
            return to_block(value)
         end
         return cyclic!()
      ]], 'block-methods.tl')
      assert.matches('to_block cannot convert a cyclic table', errors[1].msg, 1, true)
   end)

   it('keeps Teal source text for parsed expressions, statements, and clones', function()
      local run = compile([=[
         local macro inspect!(value: Expression, body: Statement)
            assert(value:as_code() == '(x as integer)  + 5')
            assert(value[1]:as_code() == '(x as integer)')
            assert(clone(body):as_code() == 'local  unused: integer = 3')
            local quoted = `left?.right`
            assert(quoted:as_code() == 'left?.right')
            return `true`
         end
         return inspect!((x as integer)  + 5, local  unused: integer = 3)
      ]=])
      assert.is_true(run())
   end)

   it('concatenates statement blocks from arguments and quotes in order', function()
      local run = compile([=[
         local macro combine!(first: Statement, second: Statement)
            local quoted = ```value = value * 3```
            assert(quoted:as_code() == 'value = value * 3')
            local combined = first .. block('statements') .. quoted .. second
            assert(combined:as_code() == 'value = value + 1\nvalue = value * 3\nvalue = value + 2')
            return combined
         end
         local value = 0
         combine!(value = value + 1, value = value + 2)
         return value
      ]=])
      assert.equals(5, run())
   end)

   it('rejects concatenation with expression operands', function()
      local _, errors = tl.parse([[
         local macro invalid!(expr: Expression, stmt: Statement)
            return expr .. stmt
         end
         invalid!(1 + 2, print('no'))
      ]], 'block-methods.tl')
      assert.matches('only statement blocks can be concatenated', errors[1].msg, 1, true)
   end)

   it('materializes syntax as data without evaluating it', function()
      local run = compile([=[
         local macro inspect!(value: Statement | Expression)
            return value:as_table_block()
         end
         local value = code!(x + 5)
         local statement = code!(local x = undefined())
         local explicit = inspect!(function() end)
         return value.kind, value[1].tk, value[2].tk, statement.kind,
            statement[1].kind, explicit.kind, explicit[3].kind, explicit[5].kind
      ]=])
      assert.same({'op_add', 'x', '5', 'statements', 'local_declaration',
         'function', 'argument_list', 'statements'}, {run()})
   end)

   it('checks the builtin macro arity', function()
      local _, errors = tl.parse('return code!()', 'block-methods.tl')
      assert.matches("macro 'code' expects 1 argument, got 0", errors[1].msg, 1, true)
   end)

   it('preserves multiline tokens in table blocks', function()
      local run = compile([==[
         local value = code!([=[first
second]=])
         return value.tk
      ]==])
      assert.equals('[=[first\nsecond]=]', run())
   end)
end)

describe('global macros', function()
   it('expands declarations within their own file', function()
      local run = compile([=[
         global macro twice!(value: Expression)
            return `$value * 2`
         end
         return twice!(4)
      ]=])
      assert.equals(8, run())
   end)

   it('imports unqualified global macros through a required module', function()
      util.mock_io(finally, {
         ['global_macro_fixture.tl'] = [=[
            global macro emit!(body: Statement)
               return body .. ```value = value + 1```
            end
         ]=],
      })
      local run = compile([=[
         local macros = require('global_macro_fixture')
         local value = 0
         emit!(value = 4)
         return value
      ]=])
      assert.equals(5, run())

      local _, errors = tl.parse('emit!(print(1))', 'unrelated.tl')
      assert.matches("unknown macro 'emit'", errors[1].msg, 1, true)
   end)

   it('rejects global macro declarations inside a nested scope', function()
      local _, errors = tl.parse([[
         do
            global macro nested!() return nil end
         end
      ]], 'block-methods.tl')
      assert.matches('global macro declarations are only allowed at top level', errors[1].msg, 1, true)
   end)
end)
