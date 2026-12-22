-- Run from the checkout: luajit extras/auxlib/tests/iterator_bench.lua [rounds] [items-per-sample]
package.path = './extras/?.lua;./extras/?/init.lua;' .. package.path
local iterator = require('auxlib.iterator')
local rounds = tonumber(arg[1]) or 7
local budget = tonumber(arg[2]) or 1000000
assert(rounds >= 1 and rounds % 1 == 0 and budget > 0)

local function keep(_, v) return v % 2 == 0 end
local function double(_, v) return v * 2 end
local function value(_, v) return v end
local function large(v) return v >= 5 end
local function mapped(a)
   return iterator.from(ipairs(a)):filter(keep):map(double)
end

local function generate(a)
   return coroutine.wrap(function()
      for i = 1, #a do coroutine.yield(a[i]) end
   end)
end

local cases = {
   {'array sum', function(a)
      local n = 0
      for _, v in ipairs(a) do n = n + v end
      return n
   end, function(a) return iterator.array(a):sum() end},

   {'ipairs filter/map/sum', function(a)
      local n = 0
      for k, v in ipairs(a) do
         if keep(k, v) then n = n + double(k, v) end
      end
      return n
   end, function(a) return mapped(a):sum() end},

   {'ipairs filter/map/collect', function(a)
      local out, count = {}, 0
      for k, v in ipairs(a) do
         if keep(k, v) then
            count = count + 1
            out[count] = double(k, v)
         end
      end
      return out
   end, function(a) return mapped(a):to_array() end},

   {'pairs projection', function(_, t)
      local n = 0
      for k, v in pairs(t) do n = n + value(k, v) end
      return n
   end, function(_, t) return iterator.from(pairs(t)):sum(value) end},

   {'pairs filter/collect', function(_, t)
      local out = {}
      for k, v in pairs(t) do if keep(k, v) then out[k] = v end end
      return out
   end, function(_, t) return iterator.from(pairs(t)):filter(keep):to_map() end},

   {'array find', function(a)
      for _, v in ipairs(a) do if large(v) then return v end end
   end, function(a) return iterator.array(a):find(large) end},

   {'wrapped producer', function(a)
      local n = 0
      for v in generate(a) do n = n + v end
      return n
   end, function(a) return iterator.from(generate(a)):sum() end},
}

local function same(a, b)
   if type(a) ~= 'table' then return a == b end
   for k, v in pairs(a) do assert(v == b[k]) end
   for k, v in pairs(b) do assert(v == a[k]) end
   return true
end

local function measure(fn, a, t, iterations, tables)
   local sum, ring = 0, {}
   collectgarbage('collect')
   local start = os.clock()
   if tables then
      for i = 1, iterations do ring[i % 32 + 1] = fn(a, t) end
   else
      for _ = 1, iterations do sum = sum + fn(a, t) end
   end
   local elapsed = (os.clock() - start) * 1e9 / iterations
   if tables then assert(ring[2]) end
   return elapsed, sum
end

local function median(samples)
   table.sort(samples)
   return samples[math.ceil(#samples / 2)]
end

print(jit.version, 'median ns per traversal including cursor construction')
print('case                        items       loop     fluent    ratio')
for _, size in ipairs({16, 4096}) do
   local a, t = {}, {}
   for i = 1, size do a[i], t['k' .. i] = i, i end
   for _, case in ipairs(cases) do
      jit.flush()
      local base, fluent = {}, {}
      local expected = case[2](a, t)
      local tables = type(expected) == 'table'
      local iters = math.max(32, math.floor(budget / (case[1] == 'array find' and 5 or size)))
      assert(same(expected, case[3](a, t)))
      for i = 2, 3 do measure(case[i], a, t, math.min(iters, 1024), tables) end
      for round = 1, rounds do
         local sums = {}
         for j = 0, 1 do
            local i = 2 + (round + j) % 2
            local samples = i == 2 and base or fluent
            samples[round], sums[i] = measure(case[i], a, t, iters, tables)
         end
         assert(sums[2] == sums[3])
      end
      local plain, stream = median(base), median(fluent)
      print(('%-25s %7d %10.1f %10.1f %7.2fx'):format(case[1], size, plain, stream, stream / plain))
   end
end

print('median cursor construction, no pulls')
for _, case in ipairs({{'array', iterator.array}, {'ipairs/filter/map', mapped}}) do
   jit.flush()
   local samples, a = {}, {1, 2, 3}
   measure(case[2], a, nil, 2000, true)
   for i = 1, rounds do samples[i] = measure(case[2], a, nil, 100000, true) end
   print(('%-25s %7.1f ns'):format(case[1], median(samples)))
end
