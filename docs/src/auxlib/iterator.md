# Iterators

`auxlib.iterator` wraps Lua iterators in single-pass streams. Each callback receives the values that a generic `for` loop would see, in the same order.

````teal
local iterator = require("auxlib.iterator")

local scores: {string:integer} = { Ada = 12, Lin = 7, Sam = 30 }
local selected = iterator.from(pairs(scores))
   :filter(|_, score| -> score >= 10)
   :to_map()
print(selected.Ada, selected.Sam) -- 12  30

local numbers: {integer} = {4, 12, 7, 30}
local doubled = iterator.from(ipairs(numbers))
   :filter(|_, n| -> n >= 10)
   :map(|_, n| -> n * 2)
   :sum()
print(doubled) -- 84

local readings = iterator.from(coroutine.wrap(function()
   coroutine.yield(10)
   coroutine.yield(20)
   coroutine.yield(30)
end))
print(readings:take(2):sum(), readings:next()) -- 30  30
````

## Sources and consumption

| Source | Yields |
| --- | --- |
| `from(step, state, initial)` | All results of `step(state, control)`. The first result becomes the next control. The initial control defaults to nil. |
| `from(pull)` | All results of successive calls to `pull()`, including `string.gmatch`, `file:lines()`, and wrapped coroutines. |
| `array(t)` | Consecutive array values starting at index 1, stopping at the first absent entry. |
| `range(last)`, `range(first, last, step?)` | Integers from the start through the inclusive limit. The start and step default to 1. A negative step counts down. |
| `once(value)`, `empty()` | One non-nil value or an empty stream. |

A nil first result ends the source. A first result of `false` is an item. Subsequent result slots may contain nil, including trailing nils. A wrapped generator should finish with a bare return or nil. Lua exposes a non-nil final return from a wrapped coroutine as another result, and a subsequent resume raises an error. Producer and callback errors propagate.

Teal infers the types of values yielded by wrapped functions. When a coroutine yields several values and finishes with a bare return, its later result slots can also be nil on completion. Teal retains those nullable types in callbacks. A nil check narrows the field before use.

Transforming a stream consumes nothing until the result is read. `s:next()` pulls one item, and `for k, v in s:iter() do ... end` iterates from the current position. All derived streams share the upstream cursor. Breaking out of a loop leaves the next item available. To traverse the same items twice, construct a new source or collect them in a table.

## Implementing your own iterators

`iterator.Stream<T, ...Rest>` is an interface. It combines six smaller
interfaces with stream operations such as `map`, `take` and `find`. A library
can implement just the operations it supports. The type parameters describe
one yield in order, so `Iterator<integer, string>` yields an index and a string.

| Interface | Contract |
| --- | --- |
| `Iterator<T, ...Rest>` | `next()` pulls one item. A nil first result signals exhaustion. |
| `Iterable<T, ...Rest>` | `iter()` returns a step function, the receiver as state and nil as the initial control. |
| `Filterable<T, ...Rest>` | `filter(predicate)` returns the receiver's type, preserving all yield types. |
| `Reducible<T, ...Rest>` | `reduce(seed, step)` carries an accumulator of the seed's type. |
| `Collectable<T, ...Rest>` | `to_array()` collects one value per item and `to_map()` collects key/value pairs. |
| `Summable<T, ...Rest>` | `sum(project)` sums a numeric projection. A stream of single numeric values also supports `sum()`. |

For example, a countdown can participate in a pipeline with just `next()`.
The same interface works for the second input of `zip_with` and the iterator
returned by a `flat_map` callback.

````teal
local iterator = require("auxlib.iterator")

local record Countdown is iterator.Iterator<integer>
   remaining: integer
end

function Countdown:next(): integer | nil
   local n = self.remaining
   if n == 0 then return nil end
   self.remaining = n - 1
   return n
end

Countdown.remaining = 3
print(iterator.once(4):chain(Countdown):sum()) -- 10
````

To start a stream from a custom cursor, wrap its `next` method in a generator,
as in `iterator.from(function(): integer | nil return Countdown:next() end)`.
If the library already returns a Lua iterator triple, use
`iterator.from(collection:iter())`.

Interfaces describe method signatures. Your library supplies the implementations.
The [pipeline operators](#teal-operators) call methods directly, so a collection
can run its own optimized loop. For example, a type implementing only
`Filterable<integer>` and `Reducible<integer>` can use the following pipeline
after importing `?>` and `+=>`.

````teal
local total = batch ?> n -> n > 0 +=> {0, |acc, n| -> acc + n}
````

Operations that change the element type, such as `map`, can declare a result
specific to the collection.

## Transformations

| Method | Result |
| --- | --- |
| `map(f)` | Each result tuple from `f(...)`. A nil first result raises an error. |
| `filter(p)` | The entire input tuple whenever `p(...)` is true. |
| `filter_map(f)` | Each result tuple from `f(...)` whose first result is non-nil. |
| `flat_map(f)` | All items of each iterator returned by `f(...)`, in encounter order. |
| `tap(f)` | Call `f(...)` on each pulled item and forward the original tuple. |
| `keys()`, `values()` | Project a pair onto its key or value. Projecting nil into the first slot raises an error. |
| `enumerate()` | Prefix each item with its 1-based position. |
| `take(n)`, `drop(n)` | Keep or skip up to `n` items. Taking zero performs zero pulls. |
| `take_while(p)`, `drop_while(p)` | Keep or skip the leading run that satisfies `p`. Taking consumes the first failing item to discover the boundary. Dropping forwards it. |
| `chain(other)` | This stream followed by an iterator with the same yield types. |
| `zip_with(other, f)` | Combine one value from each input using `f(left, right)`. Pulls left first, so the last left item can be consumed when the right stream ends. |
| `distinct_by(key)` | First item for each key returned by the callback. Retains one set entry per distinct key. |
| `chunks(n)` | Dense arrays of up to `n` values. The final array can be short. |

## Terminals

| Method | Result |
| --- | --- |
| `first()`, `find(p)` | First item or first match, including all result slots. Returns nil at exhaustion. |
| `any(p)`, `all(p)` | Stop at the first match or failure. On an empty stream they return false and true respectively. |
| `each(f)` | Call `f(...)` for each item. |
| `count(p?)` | Number of items, optionally counting only matches. |
| `sum(project?)` | Sum of numeric values or of `project(...)`. Returns zero at exhaustion. |
| `reduce(seed, step)` | Repeatedly apply `step(accumulator, ...)`. An empty stream returns the seed. |
| `to_array()` | Collect a one-value stream into a dense array in encounter order. |
| `to_map()` | Assign each key/value pair to a table. Repeated keys use the last value. A nil value removes its key. |
| `group_by(key)` | Collect a one-value stream into dense arrays indexed by `key(value)`. |

## Teal operators

Import the operators you use from `auxlib.iterator.operators`. Their operands have the same types and evaluation order as the corresponding methods.

````teal
local iterator = require("auxlib.iterator")
local macro (?>)! = require("auxlib.iterator.operators").(?>)!
local macro (||>)! = require("auxlib.iterator.operators").(||>)!
local macro (+=>)! = require("auxlib.iterator.operators").(+=>)!

local total = iterator.range(5)
   ?> n -> n % 2 == 1
   ||> n -> n * 2
   +=> n -> n -- 18
````

| Expression | Method |
| --- | --- |
| `s \|\|> f` | `s:map(f)` |
| `s ?> p` | `s:filter(p)` |
| `s ?>> p` | `s:filter(p):values()` |
| `s +=> f` | `s:sum(f)` |
| `s +=> {seed, step}` | `s:reduce(seed, step)` |

The operators chain from left to right. A short callback ends at the next
iterator operator, so `s ||> n -> n * x +=> relu` means
`s:map(n -> n * x):sum(relu)`. To run a pipeline inside a callback,
put that pipeline in parentheses, as in `rows ||> row -> (iterator.array(row) +=> n -> n)`.

General piping and field bindings live in [auxlib.operators](operators.md).

Run `luajit extras/auxlib/tests/iterator_bench.lua` from the checkout to compare common pipelines with handwritten loops and measure cursor construction separately.
