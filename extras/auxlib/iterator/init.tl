--#pragma strict_nil on

local core = require("auxlib.iterator.core")
local sources = require("auxlib.iterator.sources")
local transforms = require("auxlib.iterator.transforms")
local terminals = require("auxlib.iterator.terminals")

--- Build single-pass streams. Callbacks receive all values in Lua yield order.
local record Iterator
   record Stream<T, ...Rest>
      --- Pull one item, or nil at exhaustion. Later result slots can be nil.
      next: function(self: Stream<T, Rest...>): (T | nil, (Rest | nil)...)
      --- Expose this cursor to Lua's generic for loop.
      iter: function(self: Stream<T, Rest...>): (function(Stream<T, Rest...>, ? T): (T, Rest...), Stream<T, Rest...>, nil)

      map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): (U, More...)): Stream<U, More...>
      filter: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): Stream<T, Rest...>
      filter_map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): (U | nil, More...)): Stream<U, More...>
      flat_map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): Stream<U, More...>): Stream<U, More...>
      tap: function(self: Stream<T, Rest...>, function(T, Rest...)): Stream<T, Rest...>
      take: function(self: Stream<T, Rest...>, integer): Stream<T, Rest...>
      drop: function(self: Stream<T, Rest...>, integer): Stream<T, Rest...>
      take_while: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): Stream<T, Rest...>
      drop_while: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): Stream<T, Rest...>
      chain: function(self: Stream<T, Rest...>, Stream<T, Rest...>): Stream<T, Rest...>
      enumerate: function(self: Stream<T, Rest...>): Stream<integer, T, Rest...>
      distinct_by: function<K>(self: Stream<T, Rest...>, function(T, Rest...): K): Stream<T, Rest...>

      keys: function<V>(self: Stream<T, V>): Stream<T>
      values: function<V>(self: Stream<T, V>): Stream<V>
      chunks: function(self: Stream<T>, integer): Stream<{T}>
      zip_with: function<V, U, ...More>(self: Stream<T>, Stream<V>, function(T, V): (U, More...)): Stream<U, More...>

      first: function(self: Stream<T, Rest...>): (T | nil, (Rest | nil)...)
      find: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): (T | nil, (Rest | nil)...)
      any: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): boolean
      all: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): boolean
      each: function(self: Stream<T, Rest...>, function(T, Rest...))
      count: function(self: Stream<T, Rest...>, ? function(T, Rest...): boolean): integer
      reduce: function<A>(self: Stream<T, Rest...>, A, function(A, T, Rest...): A): A
      sum: function(self: Stream<T, Rest...>, function(T, Rest...): number): number
      sum: function(self: Stream<integer>): integer
      sum: function(self: Stream<number>): number
      to_array: function(self: Stream<T>): {T}
      to_map: function<V>(self: Stream<T, V>): {T:V}
      group_by: function<K>(self: Stream<T>, function(T): K): {K:{T}}
   end

   --- Wrap the iterator, state, and control returned by pairs or ipairs.
   from: function<S, K, ...Rest>(function(S, K): (K, Rest...), S, K): Stream<K, Rest...>
   from: function<S, K, ...Rest>(function(S, K | nil): (K | nil, Rest...), S, ? K): Stream<K, Rest...>
   --- Call a generator without arguments, including a wrapped coroutine.
   from: function<T, ...Rest>(function(): (T | nil, Rest...)): Stream<T, Rest...>
   array: function<T>({T}): Stream<T>
   range: function(integer, ? integer, ? integer): Stream<integer>
   once: function<T>(T): Stream<T>
   empty: function<T>(): Stream<T>
end

-- All instances share the same method table. The public type retains the
-- heterogeneous results that the internal Lua calling convention forwards.
for name, method in pairs(transforms as {string:any}) do core.methods[name] = method end
for name, method in pairs(terminals as {string:any}) do core.methods[name] = method end
return sources as Iterator
