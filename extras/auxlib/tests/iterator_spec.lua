local iterator = require('auxlib.iterator')
local tl = require('teal.api.v2')

local function pack(...)
   return {n = select('#', ...), ...}
end

local function check(source)
   local ast, errors = tl.parse('--#pragma strict_nil on\n' .. source, 'iterator-fixture.tl')
   assert.same({}, errors)
   return tl.check(ast, 'iterator-fixture.tl', {gen_target = '5.1', gen_compat = 'off', feat_strict_nil = 'on'})
end

describe('auxlib.iterator', function()
   it('preserves the native control even when a downstream stage changes the first result', function()
      local controls, state = {}, {}
      local function step(s, k)
         assert.equals(state, s)
         controls[#controls+1] = pack(k)
         if k == nil then return false, nil, 'first', nil end
         if k == false then return 2, nil, 'second', nil end
      end
      local s = iterator.from(step, state, nil)
         :filter(function(...) assert.equals(4, select('#', ...)); return true end)
         :map(function(k, _, v, ...) return v, k, ... end)
      assert.same(pack('first', false, nil), pack(s:next()))
      assert.same(pack('second', 2, nil), pack(s:next()))
      assert.is_nil(s:next())
      assert.is_nil(s:next())
      assert.same({pack(nil), pack(false), pack(2)}, controls)
   end)

   it('calls wrapped producers with zero arguments and never resumes them after EOF', function()
      local calls = 0
      local pull = coroutine.wrap(function(...)
         assert.equals(0, select('#', ...))
         calls = calls + 1
         assert.equals(0, select('#', coroutine.yield(false)))
         calls = calls + 1
         coroutine.yield(12)
      end)
      local s = iterator.from(pull)
      assert.equals(0, s:take(0):count())
      assert.equals(0, calls)
      assert.same({false}, s:take(1):to_array())
      assert.equals(1, calls)
      local got = {}
      for value in s:iter() do got[#got + 1] = value end
      assert.same({12}, got)
      assert.equals(0, s:count())
      local broken = iterator.from(coroutine.wrap(function() error('producer failed') end))
      local ok, problem = pcall(function() broken:next() end)
      assert.is_false(ok)
      assert.matches('producer failed', problem, 1, true)
   end)

   it('distinguishes explicit nil state from a zero-argument pull', function()
      local calls = 0
      local function step(...)
         assert.equals(2, select('#', ...))
         local state, control = ...
         assert.is_nil(state)
         calls = calls + 1
         if control == nil then return 1 end
         return nil, 'ignored'
      end
      local s = iterator.from(step, nil, nil)
      local f, state, control = s:iter()
      assert.equals(1, f(state, control))
      assert.is_nil(s:next())
      assert.is_nil(f(state, 1))
      assert.equals(2, calls)
   end)

   it('treats a LuaJIT null pointer as a yielded cdata value', function()
      local null = require('ffi').cast('void *', nil)
      assert.is_true(null == nil)
      local s = iterator.array({null, false}):filter(function() return true end)
      assert.equals('cdata', type(s:next()))
      assert.is_false(s:next())
      assert.is_true(iterator.once(null):any(function() return true end))
      assert.equals(2, iterator.array({null, false}):count())
   end)

   it('preserves order, holes and the cursor across transformations and consumers', function()
      local a = {2, false, 7, nil, 90}
      assert.same({2, false, 7}, iterator.array(a):to_array())
      assert.same({[1]=2,[3]=7}, iterator.from(ipairs(a)):filter(function(_,v) return v ~= false end):to_map())
      assert.same({3, 2, 1}, iterator.range(3, 1, -1):to_array())
      assert.has_error(function() iterator.range(1, 2, 0) end)
      local s = iterator.range(5)
      assert.same({2, 3}, s:drop(1):take(2):to_array())
      assert.equals(4, s:first())
      assert.equals(5, s:next())
      assert.is_nil(s:next())
      local raw = iterator.from(pairs({[false]='key'}))
      assert.equals('key', raw:values():first())
   end)

   it('composes stateful operations and ends infinite streams on demand', function()
      local seen = {}
      local s = iterator.range(1, 10):drop_while(function(n) return n < 3 end)
         :take_while(function(n) return n < 8 end)
         :tap(function(n) seen[#seen+1] = n end)
         :filter_map(function(n) if n % 2 == 1 then return n end end)
         :chain(iterator.once(5)):distinct_by(function(n) return n end)
      assert.same({{3,5},{7}}, s:chunks(2):to_array())
      assert.same({3,4,5,6,7}, seen)
      local infinite = iterator.from(function() return 'x' end):enumerate():take(3)
      assert.same({'x','x','x'}, infinite:to_map())
      assert.same({2,2,3,3}, iterator.range(3):flat_map(function(n)
         return n == 1 and iterator.empty() or iterator.array({n,n})
      end):to_array())
      assert.same({11,22}, iterator.range(3):zip_with(iterator.array({10,20}), function(a,b) return a+b end):to_array())
   end)

   it('forwards mixed and trailing nils through wide predicates and reductions', function()
      local function source()
         return iterator.from(coroutine.wrap(function()
            for i=1,12000 do coroutine.yield(i, false, nil, 'v', nil) end
         end))
      end
      local function matches(i, ...) assert.equals(4, select('#', ...)); return i == 12000 end
      assert.same(pack(12000,false,nil,'v',nil), pack(source():find(matches)))
      local n, a, b, c, d, e = source():filter(matches):enumerate():next()
      assert.same(pack(1,12000,false,nil,'v',nil), pack(n,a,b,c,d,e))
      assert.equals(4, source():take(1):reduce(0, function(acc, _, ...) return acc + select('#', ...) end))
      assert.has_error(function() iterator.once(2):map(function() end):next() end)
      assert.has_error(function() iterator.from(ipairs({1})):to_array() end)
      assert.has_error(function() iterator.from(function() return 1 end):to_map() end)
   end)

   it('short-circuits terminals and handles empty and duplicate keys', function()
      assert.is_true(iterator.empty():all(error))
      assert.is_false(iterator.empty():any(error))
      assert.equals(0, iterator.empty():sum())
      assert.is_false(iterator.empty():reduce(false, error))
      local s = iterator.array({false,3,5})
      assert.is_true(s:any(function(v) return v == false end))
      assert.is_false(s:all(function(v) return v < 2 end))
      assert.equals(5, s:first())
      assert.same({odd={1,3}, even={2,4}}, iterator.range(4):group_by(function(n)
         return n%2 == 0 and 'even' or 'odd'
      end))
      assert.same({x=3}, iterator.range(3):map(function(n) return 'x',n end):to_map())
   end)

   it('keeps consumed positions visible to reentrant callbacks and after an exception', function()
      local src = iterator.from(ipairs({1,2,3,4,5}))
      local filtered = src:filter(function(i)
         if i == 1 then src:next() end
         return true
      end)
      local mapped = filtered:map(function(i,v) if i == 3 then filtered:next() end; return v end)
      assert.equals(9, mapped:sum())
      assert.is_nil(src:next())
      local entries = iterator.from(pairs({a=1,b=2,c=3}))
      local count = 0
      entries:sum(function()
         count = count + 1
         if count == 1 then entries:next() end
         return 1
      end)
      assert.equals(2, count)
      src = iterator.array({1,2,3})
      assert.has_error(function() src:filter(function() return true end):map(error):sum() end)
      assert.equals(2, src:next())
   end)

   it('observes array mutations and preserves false through fused collectors', function()
      local a = {1, 2, 3}
      local s = iterator.from(ipairs(a)):filter(function(i)
         if i == 1 then a[4] = 4 end
         return i % 2 == 0
      end)
      assert.same({false, false}, s:map(function() return false end):to_array())
      local source = iterator.array({1, 2, 3})
      assert.has_error(function() source:map(function(n) return n, nil end):to_array() end)
      assert.equals(2, source:next())
      local wide = iterator.from(string.gmatch('a1 b2', '(%a)(%d)'))
      assert.same({a='1', b='2'}, wide:to_map())
   end)

   it('compiles tuple callbacks, wrapped yields and all collection operators', function()
      local result = check([[
local it = require('auxlib.iterator')
local macro (||>)! = require('auxlib.iterator.operators').(||>)!
local macro (?>)! = require('auxlib.iterator.operators').(?>)!
local macro (?>>)! = require('auxlib.iterator.operators').(?>>)!
local macro (+=>)! = require('auxlib.iterator.operators').(+=>)!
local items: {integer} = {2, 3, 5}
local entries = it.from(ipairs(items)) ?> |i, _| -> i > 1
local labels = entries ||> |i, n| -> do return tostring(i), n * 2 end
local out: {string:integer} = labels:to_map()
local selected = it.from(ipairs(items)) ?>> |_, n| -> n > 2
local total: number = selected +=> |n| -> n
local sum = it.from(coroutine.wrap(function() coroutine.yield(3); coroutine.yield(7) end)):sum()
local product = it.array(items) +=> {1, |acc, n| -> acc * n}
local input: {string:integer} = {x=8}
local v: {integer} = it.from(pairs(input)):values():to_array()
return out, total, sum, product, v
]])
      assert.same({}, result.type_errors)
      local lua = assert(tl.generate(result.ast, '5.1'))
      assert.same({{['2']=6,['3']=10},8,10,30,{8}}, {assert(loadstring(lua))()})
   end)

   it('rejects reversed callbacks, tuple truncation and mismatched accumulators', function()
      local prefix = [[local it = require('auxlib.iterator')
local t: {string:integer} = {x=2}
local s = it.from(pairs(t))
]]
      for _, bad in ipairs({
         's:each(function(k: integer, v: string) print(k, v) end)',
         'local xs = s:to_array()',
         'local xs: {string} = s:values():to_array()',
         'local a = s:reduce(0, |acc, k, v| -> k .. tostring(acc + v))',
         'local key: string = s:first()',
         'local _, v: string | nil, integer = s:next()',
      }) do assert.is_true(#check(prefix .. bad).type_errors > 0, bad) end
   end)
end)

describe('iterator callback packs', function()
   local prefix = [[
local it = require('auxlib.iterator')
local a: {number} = {1, 4, 9}
local b: {number} = {4, 9, 16}
]]
   local function run(source)
      local result = check(prefix .. source)
      assert.same({}, result.type_errors)
      local lua = assert(tl.generate(result.ast, '5.1'))
      return assert(loadstring(lua))()
   end

   it('accepts a single zip_with result followed by a projection or fold', function()
      local projected, folded = run([[
local projected: number = it.array(a):zip_with(it.array(b), |x, y| -> x * y):sum(math.sqrt)
local folded: number = it.array(a):zip_with(it.array(b), |x, y| -> x * y)
   :reduce(0.0, |acc, n| -> acc + math.sqrt(n))
return projected, folded
]])
      assert.equals(20, projected)
      assert.equals(20, folded)
   end)

   local operators = [[
local macro (||>)! = require('auxlib.iterator.operators').(||>)!
local macro (?>)! = require('auxlib.iterator.operators').(?>)!
local macro (?>>)! = require('auxlib.iterator.operators').(?>>)!
local macro (+=>)! = require('auxlib.iterator.operators').(+=>)!
]]

   it('ends the map callback at the next iterator operator', function()
      local positive, negative = run(operators .. [[
local function relu(n: number): number
   return math.max(0, n)
end
local function nn(x: number): number
   const W = {1, 2}
   return it.array(W) ||> n -> n * x +=> relu
end
return nn(3), nn(-3)
]])
      assert.equals(9, positive)
      assert.equals(0, negative)
   end)

   it('keeps comparisons and boolean expressions inside filter predicates', function()
      assert.equals(10, run(operators .. [[
return it.range(5) ?> n -> n > 1 and n < 4 ||> n -> n * 2 +=> n -> n
]]))
   end)

   it('chains pair filters, maps and a seeded fold from left to right', function()
      assert.equals(90, run(operators .. [[
return it.from(ipairs(a))
   ?>> |i, n| -> i > 1 and n > 0
   ||> n -> n + 1
   ||> n -> n * 2
   +=> {0.0, |acc, n| -> acc + n * 3}
]]))
   end)

   it('keeps a conditional in a map body before a sum', function()
      assert.equals(12, run(operators .. [[
return it.array(a) ||> n -> n > 1 ? n : -1 +=> n -> n
]]))
   end)

   it('supports both parenthesized callbacks and nested pipelines', function()
      assert.equals(14, run(operators .. [[
return it.array(a) ||> n -> (it.once(n) +=> v -> v) +=> (n -> n)
]]))
   end)

   it('types sum projections over one and two values', function()
      local squares, products = run([[
local squares: number = it.array(a):sum(|n| -> n * n)
local products: number = it.from(ipairs(a)):sum(|i, n| -> n * b[i])
return squares, products
]])
      assert.equals(98, squares)
      assert.equals(184, products)
   end)

   it('keeps key and value types from a two-result zip_with', function()
      assert.same({['1']=4, ['4']=9, ['9']=16}, run([[
local out: {string:number} = it.array(a):zip_with(it.array(b), |x, y| -> do
   return tostring(x), y
end):to_map()
return out
]]))
   end)

   it('expands a wide zip_with result before mapping back to a scalar', function()
      assert.same({'1', '9', '16'}, run([[
local out: {string} = it.array(a):zip_with(it.array(b), |x, y| -> do
   return tostring(x), y, x > 1
end):map(|s, n, use_y| -> use_y and tostring(n) or s):to_array()
return out
]]))
   end)

   it('preserves a nil slot through a mapped callback and reduce', function()
      assert.equals(43, run([[
local total: number = it.array(a):map(|n| -> do return n, nil, n * 2 end)
   :reduce(1.0, |acc, n, gap, twice| -> acc + n + (gap ?? twice))
return total
]]))
   end)

   it('enumerates a pair and passes all three values to map', function()
      assert.equals(26, run([[
return it.from(ipairs(a)):enumerate():map(|pos, i, n| -> pos + i + n):sum()
]]))
   end)

   for _, case in ipairs({
      {'an empty map result', 'it.array(a):map(|n| -> do end):count()'},
      {'an empty zip_with result', 'it.array(a):zip_with(it.array(b), |x, y| -> do end):count()'},
      {'collecting a pair as an array', 'it.array(a):zip_with(it.array(b), |x, y| -> do return x, y end):to_array()'},
      {'using a projected number as a string', 'it.array(a):zip_with(it.array(b), |x, y| -> x * y):sum(|n| -> tonumber(n:upper()) or 0)'},
      {'using the second result as a number', 'it.array(a):map(|n| -> do return n, tostring(n) end):map(|n, s| -> n * s):sum()'},
   }) do
      it('rejects ' .. case[1], function()
         local result = check(prefix .. 'return ' .. case[2])
         assert.is_true(#result.type_errors > 0, case[2])
      end)
   end
end)
