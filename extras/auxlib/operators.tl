--#pragma strict_nil on

--- Pipe values into calls and destructure named fields.
local record Operators end

--- Pass a value as the first argument of a call.
--- `value |> transform(extra)` calls `transform(value, extra)`.
--- `value |> (factory())` calls the function that `factory()` returns.
--- A chain of pipes runs from left to right. Pipes bind more tightly than
--- comparisons.
--- @param value Expression to evaluate once and pass to the call.
--- @param target Function or call that receives the value.
--- @return The result of the call.
macro Operators.(|>)!(value: Expression, target: Expression): Operator<infix, shift>
   if target.kind == "op_funcall" then
      local call = clone(target)
      table.insert(call[BLOCK_INDEXES.OP.E2], 1, clone(value))
      return call
   end
   return `($target)($value)`
end

--- Bind fields to const locals. Evaluate the source once. Read the fields
--- in the order in the list. Use `as` to change the name of a local.
---
--- ```teal
--- local row = { width = 3, height = 4 };
--- { width as w, height } from row
--- print(w * height)
---
--- { some_function as fn, version } from require "module.name"
--- ```
---
--- Add `;` if the previous statement can take the opening brace as an argument.
--- @param fields One or more field names in braces, with optional aliases.
--- @param source Table expression.
--- @return Statements that declare the const locals.
macro Operators.(from)!(fields: Expression, source: Expression): Operator<infix, conditional>
   local B = BLOCK_INDEXES
   while fields.kind == "paren" do fields = fields[B.PAREN.EXP] end
   assert(fields.kind == "literal_table" and #fields > 0, "from expects a nonempty list of field names in braces")

   -- Keep the source temporary inside an initializer so it cannot shadow a
   -- local in the surrounding scope. Evaluate the source before reading keys.
   local statements = ```
      local __from_value <const> = (|| -> do
         local __from_source = $source
         return
      end)()
   ```
   local declaration = statements[1]
   local names = declaration[B.LOCAL_DECLARATION.VARS]
   local annotation = names[1][1]
   local call = declaration[B.LOCAL_DECLARATION.EXPS][1]
   local initializer = call[B.OP.E1][B.PAREN.EXP]
   local result = initializer[B.FUNCTION.BODY][2][B.RETURN.EXPS]

   local seen = {}
   for i, item in ipairs(fields) do
      local field = item[B.LITERAL_TABLE_ITEM.VALUE]
      local name = field
      if field.kind == "op_as" then
         local alias = field[B.OP.E2]
         field = field[B.OP.E1]
         -- The type parser represents the bare name `table` as a map type.
         if alias.kind == "map_type" and alias.tk == "table" then
            name = block("identifier")
            name.tk = alias.tk
         else
            assert(alias.kind == "nominal_type" and #alias == 1, "from alias must be a bare name")
            name = alias[B.NOMINAL_TYPE.NAME]
         end
      end
      assert(field.kind == "identifier" and item[B.LITERAL_TABLE_ITEM.IMPLICIT_KEY],
         "from expects bare field names with optional 'as' aliases")
      assert(not seen[name.tk], "from has duplicate binding '" .. name.tk .. "'")
      seen[name.tk] = true
      names[i] = clone(name)
      table.insert(names[i], clone(annotation))
      result[i] = `__from_source.$field`
   end
   return statements
end

return Operators
