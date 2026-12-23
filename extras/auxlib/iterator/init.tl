--#pragma strict_nil on

local core = require("auxlib.iterator.core")
local sources = require("auxlib.iterator.sources")
local transforms = require("auxlib.iterator.transforms")
local terminals = require("auxlib.iterator.terminals")

--- Build single-pass streams. Callbacks receive all values in Lua yield order.
local record Iterators
   interface Iterator<T, ...Rest>
      --- Pull one item, or nil at exhaustion. Later result slots can be nil.
      next: function(self): (T | nil, (Rest | nil)...)
   end

   interface Iterable<T, ...Rest>
      --- Return the step, state and initial control for a generic for loop.
      iter: function(self): (function(self, ? T): (T, Rest...), self, nil)
   end

   interface Filterable<T, ...Rest>
      --- Keep matching items and preserve the receiver type.
      filter: function(self, function(T, Rest...): boolean): self
   end

   interface Reducible<T, ...Rest>
      --- Fold the yielded values into an accumulator.
      reduce: function<A>(self, A, function(A, T, Rest...): A): A
   end

   --- Collect single values into an array or key/value pairs into a map.
   interface Collectable<T, ...Rest>
      to_array: function(self: Collectable<T>): {T}
      to_map: function<V>(self: Collectable<T, V>): {T:V}
   end

   --- Sum a numeric projection, or sum numeric values directly.
   interface Summable<T, ...Rest>
      sum: function(self, function(T, Rest...): number): number
      sum: function(self: Summable<integer>): integer
      sum: function(self: Summable<number>): number
   end

   --- A single-pass cursor with lazy transformations and terminal operations.
   interface Stream<T, ...Rest>
      is Iterator<T, Rest...>,
         Iterable<T, Rest...>,
         Filterable<T, Rest...>,
         Reducible<T, Rest...>,
         Collectable<T, Rest...>,
         Summable<T, Rest...>

      map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): (U, More...)): Stream<U, More...>
      filter_map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): (U | nil, More...)): Stream<U, More...>
      flat_map: function<U, ...More>(self: Stream<T, Rest...>, function(T, Rest...): Iterator<U, More...>): Stream<U, More...>
      tap: function(self: Stream<T, Rest...>, function(T, Rest...)): Stream<T, Rest...>
      take: function(self: Stream<T, Rest...>, integer): Stream<T, Rest...>
      drop: function(self: Stream<T, Rest...>, integer): Stream<T, Rest...>
      take_while: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): Stream<T, Rest...>
      drop_while: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): Stream<T, Rest...>
      chain: function(self: Stream<T, Rest...>, Iterator<T, Rest...>): Stream<T, Rest...>
      enumerate: function(self: Stream<T, Rest...>): Stream<integer, T, Rest...>
      distinct_by: function<K>(self: Stream<T, Rest...>, function(T, Rest...): K): Stream<T, Rest...>

      keys: function<V>(self: Stream<T, V>): Stream<T>
      values: function<V>(self: Stream<T, V>): Stream<V>
      chunks: function(self: Stream<T>, integer): Stream<{T}>
      zip_with: function<V, U, ...More>(self: Stream<T>, Iterator<V>, function(T, V): (U, More...)): Stream<U, More...>

      first: function(self: Stream<T, Rest...>): (T | nil, (Rest | nil)...)
      find: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): (T | nil, (Rest | nil)...)
      any: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): boolean
      all: function(self: Stream<T, Rest...>, function(T, Rest...): boolean): boolean
      each: function(self: Stream<T, Rest...>, function(T, Rest...))
      count: function(self: Stream<T, Rest...>, ? function(T, Rest...): boolean): integer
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
return sources as Iterators
