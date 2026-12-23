local tl = require('teal.api.v2')
local prefix = [[local format = require('auxlib.format')
local macro f! = format.f!
]]
local function compile(source)
   local ast, errors = tl.parse(prefix .. source, 'format-fixture.tl')
   return ast, errors
end
local function run(source, compat)
   local ast, errors = compile(source)
   assert.same({}, errors)
   local checked = tl.check(ast, 'format-fixture.tl', {gen_target = '5.1', gen_compat = compat or 'off', feat_strict_nil = 'on'})
   assert.same({}, checked.type_errors)
   local output, err = tl.generate(checked.ast, '5.1')
   assert.is_nil(err)
   assert.not_matches('auxlib.format', output, 1, true)
   return assert(loadstring(output), output)()
end
local function rejects(source, message)
   local _, errors = compile(source)
   assert.is_true(#errors > 0, source)
   assert.matches(message, errors[1].msg, 1, true)
end

describe('auxlib format interpolation', function()
   it('interpolates local variables with the short string-call spelling', function()
      assert.equals('Hello Ada', run([[local name = 'Ada'; return f!"Hello {name}"]]))
      assert.equals('Hello Ada', run([[local name = 'Ada'; return format.f!('Hello {name}')]]))
   end)

   it('expands through a different module path and macro alias', function()
      assert.equals('Total 06', run([[
local macro render! = require('extras.auxlib.format').f!
local quantity = 3
return render!"Total {quantity * 2:02d}"
]]))
   end)

   for _, case in ipairs({
      {[[return f!""]], ''},
      {[[return f!"Hello"]], 'Hello'},
      {[[return f!"{{}} {{value}}"]], '{} {value}'},
      {[[local name = 'Ada'; return f!"{{{name}}}"]], '{Ada}'},
      {[[local yes, no, missing = true, false, nil; return f!"100% {yes} {no} {missing}"]], '100% true false nil'},
      {[=[return f!'quote " and \' slash \\ line\n\t\065\x42\u{1F600}']=], 'quote " and \' slash \\ line\n\tAB😀'},
      {[=[return f!"line\z   skipped"]=], 'lineskipped'},
      {[====[local name = 'Ada'; return f![=[
Hello {name}
raw\n]=]]====], 'Hello Ada\nraw\\n'},
      {[=[local row = {name = 'Ada'}; return f!"{row[\"name\"]}"]=], 'Ada'},
      {[[local row = {names = {'Ada'}}; local i = 1; return f!"{row.names[i]}"]], 'Ada'},
      {[[local row = {[-1] = 'Ada'}; return f!"{row[-1]}"]], 'Ada'},
      {[====[local function text(s: string): string return s end; return f![[{text([=[}]=])}]]]====], '}'},
      {[[local pi = 3.14159; return f!"{pi:.2f}"]], '3.14'},
      {[[local a, b = 42, 255; return f!"{a:04d} {b:08x}"]], '0042 000000ff'},
      {[[local value = 3; return f!"{value:+6.2f}"]], ' +3.00'},
      {[[local word = 'cat'; return f!"[{word:6s}][{word:-6s}][{word:.2s}]"]], '[   cat][cat   ][ca]'},
      {[[local a, b, c = 255, 8, 65; return f!"{a:#x} {b:o} {c:c}"]], '0xff 10 A'},
      {[[local value = 12.5; return f!"{value:%.1f}"]], '12.5'},
      {[[local value = 12.5; return f!"{value:}"]], '12.5'},
      {[[local n, no, missing = 3, false, nil; return f!"100% {{{n:.2f}}} {no} {missing}"]], '100% {3.00} false nil'},
   }) do
      it('handles ' .. case[1]:gsub('\n', '\\n'), function()
         assert.equals(case[2], run(case[1]))
      end)
   end

   it('applies Lua precedence and associativity to scalar expressions', function()
      assert.equals('7 9 5 512 -4 0.25 2', run([[
local a, b = 1, 2
return f!"{a + b * 3} {(a + b) * 3} {8 - 2 - a} {2 ^ 3 ^ 2} {-2 ^ 2} {2 ^ -2} {- -b}"
]]))
      assert.equals('nil true a:b 15.5', run([[
return f!"{nil} {not false and 1 < 2 or false} {'a:' .. 'b'} {0xA + .5 + 5e0:.1f}"
]]))
   end)

   it('uses the target compatibility rules for integer division and bitwise operators', function()
      assert.equals('3 9 6 2', run([[return f!"{7 // 2} {1 | 2 << 2} {~1 & 7} {(6 ~ 2) >> 1}"]], 'optional'))
   end)

   it('allows operators in indexes, calls, and method calls before a format code', function()
      assert.equals('07:3', run([[
local record Counter end
function Counter:add(a: integer, b: integer): integer return a + b end
local values = {1, 2, 3}
local i = 1
local function fn(x: integer): integer return x * 2 end
return f!"{Counter:add((fn)(values[i + 1]), #values):02d}:{values[#values]}"
]]))
   end)

   it('short circuits logical expressions inside arguments', function()
      assert.equals('yes', run([[
local function fail(): string error("unreachable") end
local function echo(s: string): string return s end
local a = "yes"
return f!"{echo(a or fail())}"
]]))
   end)

   it('supports method calls and a format separator after the call', function()
      assert.equals('3.00', run([[
local record Counter end
function Counter:read(): integer return 3 end
return f!"{Counter:read():.2f}"
]]))
   end)

   it('interpolates a function with a local argument and a method on a local', function()
      assert.equals('4:3:6', run([[
local record Counter value: integer end
function Counter:read(): integer return self.value end
function Counter:add(n: integer): integer return self.value + n end
local x = Counter
x.value = 3
local function f(c: Counter): integer return c.value + 1 end
return f!"{f(x)}:{x:read()}:{x:add(x.value)}"
]]))
   end)

   it('calls functions with reference arguments at runtime', function()
      assert.same({'3:1', 1}, {run([[
local calls = 0
local function increment(): integer calls = calls + 1; return calls end
local function echo(value: integer): integer return value end
local row = {value = 3}
local value = f!"{echo(row.value)}:{echo(increment())}"
return value, calls
]])})
   end)

   it('evaluates fields and tostring methods once in left-to-right order', function()
      assert.same({'1:2:3', '123'}, {run([[
local order = ""
local function next_value(value: integer): integer
   order = order .. tostring(value)
   return value
end
local text = f!"{next_value(1)}:{next_value(2):d}:{next_value(3)}"
return text, order
]])})
   end)

   it('keeps temporary names from shadowing caller variables', function()
      assert.equals('7:8', run([[local __auxlib_format_1 = 7; local __auxlib_format_2 = 8; return f!"{__auxlib_format_1}:{__auxlib_format_2}"]]))
   end)

   it('supports scientific, general and quoted conversions', function()
      assert.equals(string.format('%e %g %q', 12.5, 12.5, 'a"b'), run([=[local n, s = 12.5, 'a"b'; return f!"{n:e} {n:g} {s:q}"]=]))
   end)

   it('converts tostring metamethods once from left to right', function()
      local factory = run([[
return function(first: any, second: any): string return f!"{first}:{second}" end
]])
      local order = ''
      local function item(value)
         return setmetatable({}, {__tostring = function() order = order .. value; return value end})
      end
      assert.equals('a:b', factory(item('a'), item('b')))
      assert.equals('ab', order)
   end)

   it('takes only the first return value of a field expression', function()
      assert.equals('07', run([[
local function values(): (integer, integer) return 7, 9 end
return f!"{values():02d}"
]]))
   end)

   it('preserves strict-nil checks for formatted numeric fields', function()
      local source = [[return function(value: number | nil): string
return f!"{value:.2f}"
end]]
      local ast, errors = compile(source)
      assert.same({}, errors)
      local checked = tl.check(ast, 'format-fixture.tl', {feat_strict_nil = 'on'})
      assert.is_true(#checked.type_errors > 0)
      local guarded = run([[return function(value: number | nil): string
if value ~= nil then return f!"{value:.2f}" end
return "missing"
end]])
      assert.equals('1.25', guarded(1.25))
      assert.equals('missing', guarded(nil))
   end)

   it('rejects numeric formatting of a boolean during type checking', function()
      local ast, errors = compile([[local value = false; return f!"{value:d}"]])
      assert.same({}, errors)
      local checked = tl.check(ast, 'format-fixture.tl', {feat_strict_nil = 'on'})
      assert.is_true(#checked.type_errors > 0)
   end)

   it('type-checks field expressions in the caller scope', function()
      local ast, errors = compile([[return f!"{missing_name}"]])
      assert.same({}, errors)
      local checked = tl.check(ast, 'format-fixture.tl', {feat_strict_nil = 'on'})
      assert.is_true(#checked.type_errors > 0)
      assert.matches('missing_name', checked.type_errors[1].msg, 1, true)
   end)

   for _, case in ipairs({
      {[[local template = 'hello'; return f!(template)]], 'expected a literal string'},
      {[[return f!"{}"]], 'empty interpolation field'},
      {[[return f!"{x"]], "unmatched '{'"},
      {[[return f!"x}"]], "unmatched '}'"},
      {[[return f!"{row[1)}"]], "expected ']'"},
      {[[return f!"{fn(1]}"]], "expected ')'"},
      {[[return f!"{value:z}"]], 'invalid format specifier'},
      {[[return f!"{value:*d}"]], 'invalid format specifier'},
      {[[return f!"{value:100d}"]], 'width and precision'},
      {[[return f!"{value:.100f}"]], 'width and precision'},
      {[[return f!"{a, b}"]], "unexpected ','"},
      {[[return f!"{a; error('not executed')}"]], "unexpected ';'"},
      {[[return f!"{a = b}"]], "unexpected '='"},
      {[[return f!"{a?.value}"]], "unexpected '?'"},
      {[[return f!"{a as string}"]], "unexpected 'as'"},
      {[[return f!"{a is string}"]], "unexpected 'is'"},
      {[[return f!"{a ?? b}"]], "unexpected '?'"},
      {[[return f!"{other!(x)}"]], "unexpected '!'"},
      {[[return f!"{fn({1, 2})}"]], 'expected an expression'},
      {[[return f!"{(function() return 1 end)()}"]], 'expected an expression'},
      {[[return f!"{a[if]}"]], 'expected an expression'},
      {[[return f!"{a + }"]], 'expected an expression'},
      {[[return f!"{a -- comment}"]], 'comments are not allowed'},
      {[[return f!"{fn(1,)}"]], 'expected an expression'},
      {[[return f!"{a.end}"]], 'expected a name'},
      {[[return f!"{0x}"]], 'invalid number'},
      {[====[return f![[{'unterminated}]] ]====], 'unterminated string'},
   }) do
      it('rejects ' .. case[1], function() rejects(case[1], case[2]) end)
   end
end)
