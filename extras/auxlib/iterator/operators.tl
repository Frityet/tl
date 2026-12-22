--#pragma strict_nil on

--- Lazy stream transformations and terminal reductions.
local record Operators end

--- Map each yield through a function, forwarding all its results.
--- ```teal
--- local labels = values ||> |n| -> tostring(n)
--- ```
--- @param source Stream to transform.
--- @param transform Function receiving the yielded values.
macro Operators.(||>)!(source: Expression, transform: Expression): Operator<infix, pipeline>
   return `($source):map($transform)`
end

--- Filter yields, retaining every field of each matching item.
--- ```teal
--- local large = values ?> |n| -> n >= 10
--- ```
--- @param source Stream to filter.
--- @param predicate Function receiving the yielded values.
macro Operators.(?>)!(source: Expression, predicate: Expression): Operator<infix, pipeline>
   return `($source):filter($predicate)`
end

--- Filter key/value pairs and yield the selected values.
--- @param source Stream of key/value pairs.
--- @param predicate Function receiving the key and value.
macro Operators.(?>>)!(source: Expression, predicate: Expression): Operator<infix, pipeline>
   return `($source):filter($predicate):values()`
end

--- Sum projected yields or reduce from an initial accumulator.
--- ```teal
--- local total = values +=> |n| -> n
--- local product = values +=> {1, |acc, n| -> acc * n}
--- ```
--- @param source Stream to consume.
--- @param reduction Numeric projection or a pair containing the seed and reducer.
macro Operators.(+=>)!(source: Expression, reduction: Expression): Operator<infix, pipeline>
   if reduction.kind == "literal_table" then
      local item = BLOCK_INDEXES.LITERAL_TABLE_ITEM
      local message = "+=> expects a sum callback or { initial, reducer }"
      assert(#reduction == 2, message)
      for _, entry in ipairs(reduction) do assert(entry[item.IMPLICIT_KEY], message) end
      local initial, reducer = reduction[1][item.VALUE], reduction[2][item.VALUE]
      return `($source):reduce($initial, $reducer)`
   end
   return `($source):sum($reduction)`
end

return Operators
