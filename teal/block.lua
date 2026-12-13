local _tl_compat; if (tonumber((_VERSION or ''):match('[%d.]*$')) or 0) < 5.3 then local p, m = pcall(require, 'compat53.module'); if p then _tl_compat = m end end; local assert = _tl_compat and _tl_compat.assert or assert; local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local math = _tl_compat and _tl_compat.math or math; local pairs = _tl_compat and _tl_compat.pairs or pairs; local string = _tl_compat and _tl_compat.string or string; local table = _tl_compat and _tl_compat.table or table; local type = type
local errors = require("teal.errors")



local block = { Block = {}, Source = {} }
































































































































































local BLOCK_INDEXES = {
   PRAGMA = {
      KEY = 1,
      VALUE = 2,
   },
   IF_BLOCK = {
      COND = 1,
      BODY = 2,
   },
   WHILE = {
      COND = 1,
      BODY = 2,
   },
   FORNUM = {
      VAR = 1,
      FROM = 2,
      TO = 3,
      STEP = 4,
      BODY = 5,
   },
   FORIN = {
      VARS = 1,
      EXPS = 2,
      BODY = 3,
   },
   REPEAT = {
      BODY = 1,
      COND = 2,
   },
   DO = {
      BODY = 1,
   },
   GOTO = {
      LABEL = 1,
   },
   LABEL = {
      NAME = 1,
   },
   RETURN = {
      EXPS = 1,
   },
   FUNCTION = {
      SHORT = 1,
      TYPEARGS = 2,
      ARGS = 3,
      RETS = 4,
      BODY = 5,
   },
   LOCAL_FUNCTION = {
      NAME = 1,
      TYPEARGS = 2,
      ARGS = 3,
      RETS = 4,
      BODY = 5,
      CONST = 6,
   },
   GLOBAL_FUNCTION = {
      NAME = 1,
      TYPEARGS = 2,
      ARGS = 3,
      RETS = 4,
      BODY = 5,
   },
   RECORD_FUNCTION = {
      OWNER = 1,
      NAME = 2,
      TYPEARGS = 3,
      ARGS = 4,
      RETS = 5,
      BODY = 6,
   },
   LOCAL_MACRO = {
      NAME = 1,
      TYPEARGS = 2,
      ARGS = 3,
      RETS = 4,
      BODY = 5,
      OWNER = 6,
      IMPORT_ALIAS = 7,
      TARGET = 8,
      OPERATOR = 9,
      INTERPOLATION = 10,
   },
   LOCAL_MACROEXP = {
      NAME = 1,
      EXP = 2,
   },
   LOCAL_DECLARATION = {
      VARS = 1,
      DECL = 2,
      EXPS = 3,
      CONST = 4,
   },
   GLOBAL_DECLARATION = {
      VARS = 1,
      DECL = 2,
      EXPS = 3,
   },
   LOCAL_TYPE = {
      VAR = 1,
      VALUE = 2,
   },
   GLOBAL_TYPE = {
      VAR = 1,
      VALUE = 2,
   },
   ASSIGNMENT = {
      VARS = 1,
      OPERATOR = 2,
      EXPS = 3,
   },
   VARIABLE = {
      ANNOTATION = 1,
   },
   ARGUMENT = {
      TYPE = 1,
   },
   LITERAL_TABLE_ITEM = {
      KEY = 1,
      VALUE = 2,
      TYPED_VALUE = 3,
      IMPLICIT_KEY = 4,
   },
   OP = {
      E1 = 1,
      E2 = 2,
      SAFE = 3,
   },
   PAREN = {
      EXP = 1,
      OPERATOR_GROUPING = 2,
   },
   MACRO_QUOTE = {
      BLOCK = 1,
   },
   MACRO_VAR = {
      NAME = 1,
   },
   MACRO_INVOCATION = {
      MACRO = 1,
      ARGS = 2,
      OPERATOR = 3,
   },
   OPERATOR_SPEC = {
      BINDING = 1,
      FIXITY = 2,
      PRECEDENCE = 3,
      ASSOCIATIVITY = 4,
   },
   CAST = {
      TYPE = 1,
   },
   NEWTYPE = {
      TYPEDECL = 1,
   },
   TYPEDECL = {
      TYPE = 1,
   },
   FUNCTION_TYPE = {
      ARGS = 1,
      RETS = 2,
      MACROEXP = 4,
   },
   MACROEXP = {
      ARGS = 1,
      RETS = 2,
      EXP = 3,
   },
   RECORD = {
      ARRAY_TYPE = 1,
      INTERFACES = 2,
      FIELDS = 3,
      META_FIELDS = 4,
      WHERE_CLAUSE = 5,
   },
   INTERFACE = {
      ARRAY_TYPE = 1,
      INTERFACES = 2,
      FIELDS = 3,
   },
   RECORD_BODY = {
      FIELDS = 1,
      META_FIELDS = 2,
   },
   RECORD_FIELD = {
      NAME = 1,
      TYPE = 2,
      VAL = 3,
      METHOD = 4,
      DEFAULT_VAL = 5,
   },
   ARGUMENT_TYPE = {
      NAME = 1,
      TYPE = 2,
      VARARG = 3,
      OPTIONAL = 4,
   },
   TYPEARG = {
      NAME = 1,
      CONSTRAINT = 2,
   },
   GENERIC_TYPE = {
      TYPEARGS = 1,
      BASE = 2,
   },
   NOMINAL_TYPE = {
      NAME = 1,
   },
   NOMINAL_TYPE_PART = {
      DOT = 1,
   },
   TYPEOF_TYPE = {
      EXP = 1,
   },
   ARRAY_TYPE = {
      ELEMENT = 1,
   },
   MAP_TYPE = {
      KEYS = 1,
      VALUES = 2,
   },
}

local BLOCK_KINDS = {
   ["nil"] = true,
   ["string"] = true,
   ["number"] = true,
   ["integer"] = true,
   ["boolean"] = true,
   ["literal_table"] = true,
   ["literal_table_item"] = true,
   ["function"] = true,
   ["expression_list"] = true,
   ["if"] = true,
   ["if_block"] = true,
   ["while"] = true,
   ["fornum"] = true,
   ["forin"] = true,
   ["goto"] = true,
   ["label"] = true,
   ["repeat"] = true,
   ["do"] = true,
   ["continue"] = true,
   ["conditional"] = true,
   ["break"] = true,
   ["return"] = true,
   ["newtype"] = true,
   ["argument"] = true,
   ["type_identifier"] = true,
   ["variable_list"] = true,
   ["statements"] = true,
   ["assignment"] = true,
   ["argument_list"] = true,
   ["local_function"] = true,
   ["global_function"] = true,
   ["local_type"] = true,
   ["global_type"] = true,
   ["record_function"] = true,
   ["local_declaration"] = true,
   ["global_declaration"] = true,
   ["identifier"] = true,
   ["cast"] = true,
   ["..."] = true,
   ["."] = true,
   [":"] = true,
   [";"] = true,
   ["comment"] = true,
   ["hashbang"] = true,
   ["paren"] = true,
   ["macroexp"] = true,
   ["local_macroexp"] = true,
   ["local_macro"] = true,
   ["global_macro"] = true,
   ["macro_quote"] = true,
   ["macro_var"] = true,
   ["macro_invocation"] = true,
   ["asm_body"] = true,
   ["asm_instruction"] = true,
   ["asm_operand"] = true,
   ["typeof_expression"] = true,
   ["operator_spec"] = true,
   ["operator_use"] = true,
   ["operator_grouping"] = true,
   ["implicit_table_key"] = true,
   ["short_function"] = true,
   ["native_const"] = true,
   ["safe_navigation"] = true,
   ["compound_operator"] = true,
   ["record"] = true,
   ["interface"] = true,
   ["enum"] = true,
   ["pragma"] = true,
   ["error_block"] = true,
   ["userdata"] = true,

   ["op_not"] = true,
   ["op_len"] = true,
   ["op_unm"] = true,
   ["op_bnot"] = true,
   ["op_or"] = true,
   ["op_and"] = true,
   ["op_is"] = true,
   ["op_lt"] = true,
   ["op_gt"] = true,
   ["op_le"] = true,
   ["op_ge"] = true,
   ["op_ne"] = true,
   ["op_eq"] = true,
   ["op_bor"] = true,
   ["op_bxor"] = true,
   ["op_band"] = true,
   ["op_shl"] = true,
   ["op_shr"] = true,
   ["op_sar"] = true,
   ["op_coalesce"] = true,
   ["op_concat"] = true,
   ["op_add"] = true,
   ["op_sub"] = true,
   ["op_mul"] = true,
   ["op_div"] = true,
   ["op_idiv"] = true,
   ["op_mod"] = true,
   ["op_pow"] = true,
   ["op_as"] = true,
   ["op_funcall"] = true,
   ["op_index"] = true,
   ["op_dot"] = true,
   ["op_colon"] = true,

   ["typeargs"] = true,
   ["type_list"] = true,
   ["generic_type"] = true,
   ["typedecl"] = true,
   ["tuple_type"] = true,
   ["nominal_type"] = true,
   ["pack_expansion"] = true,
   ["typeof_type"] = true,
   ["map_type"] = true,
   ["array_type"] = true,
   ["union_type"] = true,
   ["argument_type"] = true,
   ["interface_list"] = true,
   ["record_body"] = true,
   ["record_field"] = true,
   ["question"] = true,
}

BLOCK_INDEXES.GLOBAL_MACRO = BLOCK_INDEXES.LOCAL_MACRO
block.BLOCK_INDEXES = BLOCK_INDEXES
block.BLOCK_KINDS = BLOCK_KINDS

local function simple_macro_parameter_kind(annot)
   if annot and annot.kind == "nominal_type" and #annot == 1 then
      local name = annot[BLOCK_INDEXES.NOMINAL_TYPE.NAME]
      if name.kind == "identifier" then
         if name.tk == "Statement" then return "stmt" end
         if name.tk == "Expression" then return "expr" end
      end
   end
end

function block.macro_parameter_kind(annot)
   if annot and annot.kind == "union_type" and #annot == 2 then
      local a, b = simple_macro_parameter_kind(annot[1]), simple_macro_parameter_kind(annot[2])
      if (a == "stmt" and b == "expr") or (a == "expr" and b == "stmt") then
         return "either"
      end
   else
      return simple_macro_parameter_kind(annot)
   end
end

local fixed_child_limits = {}
for kind, slots in pairs(block.BLOCK_INDEXES) do
   local last = 0
   for _, index in pairs(slots) do
      last = math.max(last, index)
   end
   fixed_child_limits[kind:lower()] = last
end


function block.child_limit(b)
   local kind = b.kind
   local fixed = fixed_child_limits[kind] or
   (kind:sub(1, 3) == "op_" and fixed_child_limits.op) or 0
   return math.max(#b, fixed)
end

function block.is_long_string(b)
   return b.kind == "string" and b.tk and b.tk:match("^%[=*%[") ~= nil
end





function block.is_macro_declaration(kind)
   return kind == "local_macro" or kind == "global_macro"
end

function block.is_statement(kind)
   return kind == "statements" or kind == "op_funcall" or kind == "typeof_expression" or
   kind == "assignment" or kind == "local_declaration" or kind == "global_declaration" or
   kind == "return" or kind == "if" or kind == "while" or kind == "fornum" or kind == "forin" or
   kind == "do" or kind == "repeat" or kind == "local_function" or kind == "global_function" or
   kind == "record_function" or kind == "newtype" or kind == "pragma" or
   kind == "local_type" or kind == "global_type" or kind == "goto" or kind == "label" or
   kind == "break" or kind == "continue" or kind == ";" or kind == "comment" or kind == "hashbang" or
   kind == "local_macroexp" or block.is_macro_declaration(kind)
end







local source_ranges = setmetatable({}, { __mode = "k" })

function block.new_source(input)
   local lines = { 1 }
   for offset in input:gmatch("\n()") do
      lines[#lines + 1] = offset
   end
   return { text = input, lines = lines }
end

function block.set_source_range(b, source, first, last)
   local start_line = source and first and source.lines[first.y]
   local end_line = source and last and source.lines[last.y]
   if start_line and end_line then
      source_ranges[b] = {
         source = source,
         first = start_line + math.max(first.x, 1) - 1,
         last = end_line + math.max(last.x, 1) + #last.tk - 2,
      }
   end
end

function block.copy_source_range(from, to)
   source_ranges[to] = source_ranges[from]
end

function block.source_text(b)
   local range = source_ranges[b]
   if range then
      return range.source.text:sub(range.first, range.last)
   end
end

function block.set_source_text(b, text)
   source_ranges[b] = text and { source = { text = text }, first = 1, last = #text } or nil
end


local load_module = require




local methods = {}

methods.as_code = function(b)
   local source = block.source_text(b)
   if source then return source end
   if b.kind == "comment" or b.kind == "hashbang" or b.kind == ";" or b.kind == "." then return b.tk end
   if b.kind == "statements" then
      local lines = {}
      for _, child in ipairs(b) do
         lines[#lines + 1] = methods.as_code(child)
      end
      return table.concat(lines, "\n")
   end
   local ast = load_module("teal.ast")
   local generator = load_module("teal.gen.lua_generator")
   return generator.generate(ast.lower_block(b), "5.4", {
      preserve_indent = true,
      preserve_hashbang = true,
   })
end

local block_mt

local function table_block(b, seen)
   assert(not seen[b], "cannot convert a cyclic block to a table block")
   seen[b] = true
   local function at(kind, tk)
      return setmetatable({ kind = kind, tk = tk, f = b.f, y = b.y, x = b.x, yend = b.yend, xend = b.xend }, block_mt)
   end
   local tbl = at("literal_table", "{")
   local function add_field(key, value)
      local item = at("literal_table_item", "[")
      item[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY] = key
      item[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE] = value
      tbl[#tbl + 1] = item
   end
   local function add_metadata(key, value)
      if value ~= nil then
         local key_block = at("string", string.format("%q", key))
         if type(value) == "string" then
            add_field(key_block, at("string", (string.format("%q", value):gsub("\\\n", "\\n"))))
         else
            add_field(key_block, at("integer", tostring(value)))
         end
      end
   end
   add_metadata("kind", b.kind)
   add_metadata("tk", b.tk)
   add_metadata("f", b.f)
   add_metadata("y", b.y)
   add_metadata("x", b.x)
   add_metadata("yend", b.yend)
   add_metadata("xend", b.xend)

   local indexes = {}
   for index in pairs(b) do
      if math.type(index) == "integer" then indexes[#indexes + 1] = index end
   end
   table.sort(indexes)
   for _, index in ipairs(indexes) do
      add_field(at("integer", tostring(index)), table_block(b[index], seen))
   end
   seen[b] = nil
   return tbl
end

methods.as_table_block = function(b)
   return table_block(b, {})
end

block_mt = {
   __index = methods,
   __tostring = function(b)
      return (b.f or "@macro") .. ":" .. (b.y or 1) .. ":" .. (b.x or 1) .. " " .. b.kind
   end,
   __concat = function(left, right)
      assert(left.kind ~= nil and right.kind ~= nil and block.is_statement(left.kind) and block.is_statement(right.kind),
      "only statement blocks can be concatenated")
      local result = setmetatable({
         kind = "statements", tk = "", f = left.f, y = left.y, x = left.x, yend = right.yend, xend = right.xend,
      }, block_mt)
      local function append(b)
         if b.kind == "statements" then
            for _, child in ipairs(b) do result[#result + 1] = child end
         else
            result[#result + 1] = b
         end
      end
      append(left)
      append(right)
      return result
   end,
}

block.metatable = block_mt

return block
