--#pragma strict_nil off
local tldebug = require("teal.debug")
tldebug.stop_tracing(true, true)


local reader = require("teal.block")
local string_contents = require("teal.lexer").string_contents
local BLOCK_INDEXES = reader.BLOCK_INDEXES
local type Block = reader.Block
local type BlockLang = reader.BlockLang
local errors = require("teal.errors")
local type Error = errors.Error
local type Where = errors.Where

local types = require("teal.types")
local type type_reflection = require("teal.reflection")
local type Type = types.Type
local type GenericType = types.GenericType
local type FirstOrderType = types.FirstOrderType
local type StructuralType = types.StructuralType
local type TypeDeclType = types.TypeDeclType
local type NominalType = types.NominalType
local type SelfType = types.SelfType
local type ArrayType = types.ArrayType
local type StringType = types.StringType
local type NumberType = types.NumberType
local type IntegerType = types.IntegerType
local type BooleanType = types.BooleanType
local type RecordLikeType = types.RecordLikeType
local type RecordType = types.RecordType
local type InterfaceType = types.InterfaceType
local type TupleType = types.TupleType
local type TypeArgType = types.TypeArgType
local type MapType = types.MapType
local type NilType = types.NilType
local type FunctionType = types.FunctionType
local type UnionType = types.UnionType
local type TupleTableType = types.TupleTableType
local type PolyType = types.PolyType
local type EnumType = types.EnumType
local type FirstClassType = types.FirstClassType
local type TypeName = types.TypeName
local type Attribute = require("teal.attributes").Attribute

local a_type = types.a_type
local raw_type = types.raw_type
local simple_types = types.simple_types

local lexer = require("teal.lexer")
local type Comment = lexer.Comment

local enum NodeKind
   "op"
   "nil"
   "string"
   "number"
   "integer"
   "boolean"
   "literal_table"
   "literal_table_item"
   "function"
   "expression_list"
   "if"
   "if_block"
   "while"
   "fornum"
   "forin"
   "goto"
   "label"
   "repeat"
   "do"
   "continue"
   "conditional"
   "break"
   "return"
   "newtype"
   "argument"
   "type_identifier"
   "variable"
   "variable_list"
   "statements"
   "assignment"
   "argument_list"
   "local_function"
   "global_function"
   "local_type"
   "global_type"
   "record_function"
   "local_declaration"
   "global_declaration"
   "identifier"
   "cast"
   "..."
   "paren"
   "macroexp"
   "local_macroexp"
   "local_macro"
   "macro_quote"
   "macro_var"
   "macro_invocation"
   "typeof_expression"
   "interface"
   "pragma"
   "error_node"
end
local enum ParseTypeListMode
   "rets"
   "decltuple"
   "casttype"
end

local parse_type: function(state: ParseState, block: Block): Type
local parse_type_list: function(state: ParseState, block: Block, mode: ParseTypeListMode): TupleType, boolean, integer, {integer: boolean}
local parse_typeargs_if_any: function(state: ParseState, block: Block): {TypeArgType}

local record Node
   is {Node}, types.Node, Where
   where self.kind ~= nil

   record ExpectedContext
      kind: NodeKind
      name: string
   end

   luajit_literal: boolean
   short_function: boolean
   has_return_annotation: boolean
   infer_returns: boolean
   inferred_rets: TupleType
   inferred_yields: TupleType
   lj_const: boolean
   safe_navigation: boolean
   optional_chain: boolean
   chain_value_type: Type
   chain_always_nil: boolean
   compound: string
   compound_value: boolean
   tk: string
   kind: NodeKind
   comments: {Comment}
   symbol_list_slot: integer
   semicolon: boolean
   hashbang: string

   unattached_comments: {Comment}
   macro_warnings: {Error}

   is_longstring: boolean

   yend: integer
   xend: integer

   -- bidirectional inference
   expected: Type
   expected_context: Node.ExpectedContext

   key: Node
   value: Node
   key_parsed: KeyParsed

   typeargs: {TypeArgType}
   min_arity: integer
   args: Node
   rets: TupleType
   body: Node
   implicit_global_function: boolean
   is_predeclared_local_function: boolean

   name: Node

   -- statements list in a `repeat`, delay closing scope
   is_repeat: boolean

   -- var declaration
   attribute: Attribute

   fn_owner: Node
   is_method: boolean
   is_self: boolean

   exp: Node
   if_parent: Node
   if_block_n: integer
   if_blocks: {Node}
   if_widens: {string: boolean}
   block_exits: boolean

   -- fornum
   var: Node
   from: Node
   to: Node
   step: Node
   fornum_modifies_control_var: boolean

   -- forin
   vars: Node
   exps: Node
   forin_modifies_control_var: boolean

   -- newtype
   newtype: TypeDeclType
   elide_type: boolean

   -- expressions
   op: Operator
   e1: Node
   e2: Node
   e3: Node
   typeof_description: type_reflection.Description
   constnum: number
   conststr: string
   failstore: boolean
   discarded_tuple: boolean
   receiver: Type

   -- table literal
   array_len: integer
   is_total: boolean
   missing: {string}

   -- goto
   label: string
   n_scope_vars: integer

   -- label
   used_label: boolean
   is_end_of_block: boolean

   casttype: Type

   -- variable
   is_lvalue: boolean

   -- macroexp
   macrodef: Node
   expanded: Node
   macro_expansion: string

   -- Private, already-escaped Lua constructor used only while compiling macros.
   -- Ordinary parse_blocks callers still receive the complete public quote AST.
   macro_quote_code: string

   argtype: Type
   itemtype: Type
   decltuple: TupleType

   -- pragma
   pkey: string
   pvalue: string

   opt: boolean

   debug_type: Type
end

-- Make ParseLang an alias for BlockLang to maintain compatibility
local type ParseLang = BlockLang

local record Operator
   y: integer
   x: integer
   arity: integer
   op: string
   prec: integer
   meta_on_operand: integer
   needs_compat: boolean
end

local enum KeyParsed
   "short"
   "long"
   "implicit"
end

local record ast
   type MacroExpansions = {integer: {integer: Node}}
   type Attribute = Attribute
   type Node = Node
   type NodeKind = NodeKind
   type Operator = Operator
   type ParseLang = ParseLang

   parse: function(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   parse_blocks: function(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   parse_macro: function(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   parse_program_block: function(input: Block, filename: string, parse_lang?: ParseLang, sites?: reader.MacroExpansions, expansions?: MacroExpansions): types.Node, {Error}, {string}
   operator: function(Node, integer, string): Operator

   -- Type parsing functions
   parse_type: function(state: ParseState, block: Block): Type
   parse_type_list: function(state: ParseState, block: Block, mode: ParseTypeListMode): TupleType, boolean, integer, {integer: boolean}
end

local attributes <total>: {Attribute: boolean} = {
   ["const"] = true,
   ["close"] = true,
   ["total"] = true,
}
local is_attribute <const>: {string:boolean} = attributes as {string:boolean}

local precedences: {integer:{string:integer}} = {
   [1] = {
      ["not"] = 11,
      ["#"] = 11,
      ["-"] = 11,
      ["~"] = 11,
   },
   [2] = {
      ["??"] = 1,
      ["or"] = 1,
      ["and"] = 2,
      ["is"] = 3,
      ["<"] = 3,
      [">"] = 3,
      ["<="] = 3,
      [">="] = 3,
      ["~="] = 3,
      ["=="] = 3,
      ["|"] = 4,
      ["~"] = 5,
      ["&"] = 6,
      ["<<"] = 7,
      [">>"] = 7,
      ["~>>"] = 7,
      [".."] = 8,
      ["+"] = 9,
      ["-"] = 9,
      ["*"] = 10,
      ["/"] = 10,
      ["//"] = 10,
      ["%"] = 10,
      ["^"] = 12,
      ["as"] = 50,
      ["@funcall"] = 100,
      ["@index"] = 100,
      ["."] = 100,
      [":"] = 100,
   },
}
local record OpKind
   op: string
   arity: integer
end
local op_kinds: {string: OpKind} = {
   op_not = { op = "not", arity = 1 },
   op_len = { op = "#", arity = 1 },
   op_unm = { op = "-", arity = 1 },
   op_bnot = { op = "~", arity = 1 },
   op_or = { op = "or", arity = 2 },
   op_and = { op = "and", arity = 2 },
   op_is = { op = "is", arity = 2 },
   op_lt = { op = "<", arity = 2 },
   op_gt = { op = ">", arity = 2 },
   op_le = { op = "<=", arity = 2 },
   op_ge = { op = ">=", arity = 2 },
   op_ne = { op = "~=", arity = 2 },
   op_eq = { op = "==", arity = 2 },
   op_bor = { op = "|", arity = 2 },
   op_bxor = { op = "~", arity = 2 },
   op_band = { op = "&", arity = 2 },
   op_shl = { op = "<<", arity = 2 },
   op_shr = { op = ">>", arity = 2 },
   op_sar = { op = "~>>", arity = 2 },
   op_coalesce = { op = "??", arity = 2 },
   op_concat = { op = "..", arity = 2 },
   op_add = { op = "+", arity = 2 },
   op_sub = { op = "-", arity = 2 },
   op_mul = { op = "*", arity = 2 },
   op_div = { op = "/", arity = 2 },
   op_idiv = { op = "//", arity = 2 },
   op_mod = { op = "%", arity = 2 },
   op_pow = { op = "^", arity = 2 },
   op_as = { op = "as", arity = 2 },
   op_funcall = { op = "@funcall", arity = 2 },
   op_index = { op = "@index", arity = 2 },
   op_dot = { op = ".", arity = 2 },
   op_colon = { op = ":", arity = 2 },
}

local record ExpansionNode
   parsed: Node
end

local record ParseState
   expansion_nodes: {Block:ExpansionNode}
   block: Block
   errs: {Error}
   filename: string
   end_alignment_hint: Error

   required_modules: {string}
   parse_lang: ParseLang
   in_local_macro: boolean
   in_macro_quote: boolean
   compact_macro_quotes: boolean
end

local node_mt: metatable<Node> = {
   __tostring = function(n: Node): string
      return n.f .. ":" .. n.y .. ":" .. n.x .. " " .. n.kind
   end
}

function ast.lang_heuristic(filename?: string, input?: string): ParseLang
   if filename then
      local pattern <const> = "(.*)%.([a-z]+)$"
      local _, extension = filename:match(pattern)
      extension = extension and extension:lower()

      if extension == "tl" then
         return "tl"
      elseif extension == "lua" then
         return "lua"
      end
   end
   if input then
      return (input:match("^#![^\n]*lua[^\n]*\n")) and "lua" or "tl"
   end
   return "tl"
end

--TODO make `node` instead be a subtype of `Where` with xend/yend
local function end_at(node: Node, block: Block)
   if block then
      if block.yend then
         node.yend = block.yend
      end
      if block.xend then
         node.xend = block.xend
      end
   end
end

local function block_number_value(b: Block): number, string
   if b and (b.kind == "integer" or b.kind == "number") then
      local text = b.tk
      if text:find("_", 1, true) then text = text:gsub("_", "") end
      if text:byte(1) == 48 and (text:byte(2) == 98 or text:byte(2) == 66)
         and text:match("^0[bB][01]+$") then
         return tonumber(text:sub(3), 2), text
      end
      return tonumber(text), text
   end
   return nil
end

local function new_node(state: ParseState, block: Block, kind?: NodeKind): Node
   if not block then
      return nil
   end

   local bkind = block.kind as string
   if bkind == "error_block" then
      bkind = "error_node"
   end

   local node = setmetatable({
      f = state.filename,
      y = block.y,
      x = block.x,
      tk = block.tk,
      kind = kind or (bkind as NodeKind),
      yend = block.yend,
      xend = block.xend,
   } as Node, node_mt)
   return node
end

local function fail(state: ParseState, block: Block, msg: string): boolean
   table.insert(state.errs, {
      filename = state.filename,
      y = block and block.y or 1,
      x = block and block.x or 1,
      msg = assert(msg, "syntax error, but no error message provided"),
   })
   return false
end

local parse_block: function(state: ParseState, block: Block): Node
local parse_expression: function(state: ParseState, block: Block): Node

local function parse_list(state: ParseState, block: Block, node: Node, parse_fn: function(ParseState, Block):Node): Node
   if not block then return node end
   for _, item_block in ipairs(block) do
      local parsed_item = parse_fn(state, item_block)
      if parsed_item then
         table.insert(node, parsed_item)
      end
   end
   return node
end

local function parse_expression_list(state: ParseState, block: Block): Node
   if not block then
      -- empty expr list
      local dummy_block: Block = { kind = "expression_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      return new_node(state, dummy_block, "expression_list")
   end
   local node = new_node(state, block, "expression_list")
   if not node then
      local dummy_block: Block = { kind = "expression_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "expression_list")
   end
   return parse_list(state, block, node, parse_expression)
end

local function parse_variable_list(state: ParseState, block: Block, as_expression: boolean): Node
   if not block then
      -- Create a dummy block for an empty variable list
      local dummy_block: Block = { kind = "variable_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      return new_node(state, dummy_block, "variable_list")
   end
   local node = new_node(state, block, "variable_list")
   if not node then
      local dummy_block: Block = { kind = "variable_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "variable_list")
   end
   for _, var_block in ipairs(block) do
      local var_node: Node
      if not as_expression and var_block.kind == "identifier" then
         var_node = new_node(state, var_block)
         if var_block[BLOCK_INDEXES.VARIABLE.ANNOTATION] then
            local annotation = var_block[BLOCK_INDEXES.VARIABLE.ANNOTATION]
            if is_attribute[annotation.tk] and var_node then
               var_node.attribute = annotation.tk as Attribute
            end
         end
      else

         var_node = parse_expression(state, var_block)
      end

      if var_node then
         table.insert(node, var_node)
      end
   end
   return node
end

local function parse_argument_list(state: ParseState, block: Block): Node, integer
   if not block then
      local dummy_block: Block = { kind = "argument_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      return new_node(state, dummy_block, "argument_list")
   end

   local node = new_node(state, block, "argument_list")
   if not node then
      local dummy_block: Block = { kind = "argument_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "argument_list")
   end

   local min_arity = 0
   local has_varargs = false

   for _, arg_block in ipairs(block) do
      local arg_node = new_node(state, arg_block, "argument")
      if not arg_node then
         fail(state, arg_block, "invalid argument")
      else
         local type_block = arg_block[BLOCK_INDEXES.ARGUMENT.TYPE]
         if type(type_block) == "table" and type_block.kind then
            arg_node.argtype = parse_type(state, type_block)
         end

         local is_optional = false
         local vararg_name: Node
         for _, child in ipairs(arg_block) do
            if type(child) == "table" then
               if child.kind == "question" then
                  is_optional = true
               elseif not vararg_name and child.kind == "identifier" then
                  vararg_name = new_node(state, child, "identifier")
               end
            end
         end

         if arg_node.tk == "..." then
            arg_node.name = vararg_name
            has_varargs = true
            is_optional = true
         else
            if not is_optional and not has_varargs then
               min_arity = min_arity + 1
            end
         end

         arg_node.opt = is_optional

         table.insert(node, arg_node)
      end
  end

   return node, min_arity
end

local comment_node_kinds: {string:boolean} = {
   ["local_declaration"] = true,
   ["global_declaration"] = true,
   ["local_function"] = true,
   ["global_function"] = true,
   ["record_function"] = true,
   ["local_type"] = true,
   ["global_type"] = true,
   ["local_macroexp"] = true,
   ["local_macro"] = true,
   ["global_macro"] = true,
}

local function comment_block_to_comment(cb: Block): Comment
   return {
      x = cb.x,
      y = cb.y,
      text = cb.tk or "",
   }
end

local function comment_block_end_y(cb: Block): integer
   if cb.yend then
      return cb.yend
   end
   local text = cb.tk or ""
   local _, newlines = string.gsub(text, "\n", "")
   return cb.y + newlines
end

local function is_long_comment_block(cb: Block): boolean
   local text = cb.tk or ""
   return text:match("^%-%-%[(=*)%[") ~= nil
end

local function extract_attached_comments(pending: {Block}, target: Block): {Comment}
   if #pending == 0 then
      return nil
   end

   local last = pending[#pending]
   if is_long_comment_block(last) then
      local diff_y = target.y - comment_block_end_y(last)
      -- we want to attach only long comments that end just before the token
      if diff_y >= 0 and diff_y <= 1 then
         table.remove(pending, #pending)
         return { comment_block_to_comment(last) }
      else
         return nil
      end
   end

   local diff_y = target.y - last.y
   if diff_y < 0 or diff_y > 1 then
      return nil
   end

   local first = 1
   for i = #pending, 2, -1 do
      local prev = pending[i - 1]
      if is_long_comment_block(prev) then
         first = i
         break
      end
      -- we want to attach only consecutive comments
      if pending[i].y - prev.y > 1 then
         first = i
         break
      end
   end

   local comments: {Comment} = {}
   local count = #pending
   for i = first, count do
      comments[#comments + 1] = comment_block_to_comment(pending[i])
      pending[i] = nil
   end
   return comments
end

local function flush_unattached_comments(node: Node, pending: {Block})
   if #pending == 0 then
      return
   end
   if not node.unattached_comments then
      node.unattached_comments = {}
   end
   local out = node.unattached_comments
   local at = #out
   for i = 1, #pending do
      out[at + i] = comment_block_to_comment(pending[i])
      pending[i] = nil
   end
end

local function parse_statements(state: ParseState, block: Block, toplevel?: boolean): Node
   if not block then
      local dummy_block: Block = { kind = "statements", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      return new_node(state, dummy_block, "statements")
   end

   local node = new_node(state, block, "statements")
   local pending_comments: {Block}

   if block[1] and block[1].kind == "hashbang" then
      node.hashbang = block[1].tk
   end

   local parsed_item: Node
   for _, item_block in ipairs(block) do
      if item_block.kind == "comment" then
         if not pending_comments then pending_comments = {} end
         pending_comments[#pending_comments + 1] = item_block
      elseif item_block.kind == ";" then
         if #node > 0 then
            node[#node].semicolon = true
         end
      elseif item_block.kind ~= "hashbang" then
         parsed_item = parse_block(state, item_block)
         local tracked = state.expansion_nodes and state.expansion_nodes[item_block]
         if tracked then tracked.parsed = parsed_item end
         if parsed_item then
            if pending_comments and comment_node_kinds[item_block.kind] then
               local attached = extract_attached_comments(pending_comments, item_block)
               if attached then
                  parsed_item.comments = attached
               end
            end

            if toplevel and pending_comments then
               flush_unattached_comments(node, pending_comments)
            end
            pending_comments = nil

            -- flatten nested statements:
            if parsed_item.kind == "statements" then
               for _, c in ipairs(parsed_item) do
                  table.insert(node, c)
               end
            else
               table.insert(node, parsed_item)
            end
         end
      end
   end

   if toplevel and pending_comments then
      flush_unattached_comments(node, pending_comments)
   end

   return node
end

local function node_is_require_call(n: Node): string
   if n.kind == "op" and n.op.op == "." then
      -- `require("str").something`
      return node_is_require_call(n.e1)
   elseif n.kind == "op" and n.op.op == "@funcall"
      and n.e1.kind == "variable" and n.e1.tk == "require"
      and n.e2.kind == "expression_list" and #n.e2 == 1
      and n.e2[1].kind == "string"
   then
      -- `require("str")`
      return n.e2[1].conststr
   end
   return nil -- table.insert cares about arity
end

local block_to_constructor: function(state: ParseState, block: Block): Node

-- A quote is data, not a program to type-check. During macro compilation, emit
-- its Lua constructor directly instead of allocating and walking three AST
-- nodes for every metadata field and every child. This path is private to
-- parse_macro: the public block-to-AST API retains its ordinary table nodes.
local quote_position_fields = { "y", "x", "yend", "xend" }

local function quote_string(value: string): string
   -- %q can spell a newline as a backslash followed by a physical newline.
   -- Keep each constructor on one line so the generator's source positions
   -- continue to describe the macro body, including multiline string tokens.
   return (string.format("%q", value):gsub("\\\n", "\\n"))
end

local function emit_quote(state: ParseState, b: Block, out: {string}): boolean
   if b.kind == "macro_invocation" then
      fail(state, b, "macro invocations cannot appear inside macro quotes")
      out[#out + 1] = "{}"
      return false
   elseif b.kind == "macro_var" then
      local name_block = b[BLOCK_INDEXES.MACRO_VAR.NAME]
      local name = name_block and name_block.tk or ""
      out[#out + 1] = "clone(" .. name .. "," .. quote_string(name) .. ")"
      return true
   end

   out[#out + 1] = "{kind=" .. quote_string(b.kind)
   if b.tk and b.tk ~= "" then
      out[#out + 1] = ",tk=" .. quote_string(b.tk)
   end
   local fields = b as {string:any}
   for _, key in ipairs(quote_position_fields) do
      local value = fields[key]
      if value then
         out[#out + 1] = "," .. key .. "=" .. tostring(value)
      end
   end

   -- Block children may be sparse. Do not use ipairs or the array border to
   -- serialize them: callers can construct blocks with optional fixed slots.
   local keys: {integer} = {}
   for key, value in pairs(b as {string|integer:any}) do
      if key is integer and value and value is Block then
         keys[#keys + 1] = key
      end
   end
   table.sort(keys)
   local has_splice = false
   for _, key in ipairs(keys) do
      out[#out + 1] = ",[" .. tostring(key) .. "]="
      if emit_quote(state, b[key], out) then has_splice = true end
   end
   out[#out + 1] = "}"
   return has_splice
end

parse_expression = function(state: ParseState, block: Block): Node
   if not block then return nil end

   local tracked = state.expansion_nodes and state.expansion_nodes[block]
   local kind = block.kind
   local op_info = op_kinds[kind]

   if op_info then
      -- Operator nodes are the common expression case. Allocate their final
      -- shape at once instead of making a token-shaped node, deleting tk, and
      -- growing its hash part as operands and navigation flags are added.
      local node = setmetatable({
         f = state.filename,
         y = block.y,
         x = block.x,
         yend = block.yend,
         xend = block.xend,
         kind = "op",
         op = {
            y = block.y,
            x = block.x,
            arity = op_info.arity,
            op = op_info.op,
            prec = precedences[op_info.arity][op_info.op],
         },
         e1 = parse_expression(state, block[BLOCK_INDEXES.OP.E1]),
         safe_navigation = block[BLOCK_INDEXES.OP.SAFE] ~= nil,
      } as Node, node_mt)
      if not node.e1 then
         -- Create a dummy error node if first expression failed to parse
         local dummy_block: Block = { kind = "error_block", y = block.y or 1, x = block.x or 1, tk = "", yend = block.yend or 1, xend = block.xend or 1 }
         node.e1 = new_node(state, dummy_block, "error_node")
      end
      if op_info.arity == 2 then
         if op_info.op == "@funcall" then
            node.e2 = parse_expression_list(state, block[BLOCK_INDEXES.OP.E2])
            local r = node_is_require_call(node)
            if not r and node.kind == "op" and node.op and node.e1.kind == "variable" and node.e1.tk == "pcall" then
               if node.e2 and #node.e2 == 2 then
                  local arg1 = node.e2[1]
                  local arg2 = node.e2[2]
                  if arg1.kind == "variable" and arg1.tk == "require" and arg2.kind == "string" and arg2.conststr then
                     r = arg2.conststr
                  end
               end
            end
            if r then
               table.insert(state.required_modules, r)
            end
         elseif op_info.op == "as" or op_info.op == "is" then
            node.e2 = new_node(state, block[BLOCK_INDEXES.OP.E2], "cast")
            if node.e2 and block[BLOCK_INDEXES.OP.E2] and block[BLOCK_INDEXES.OP.E2] then
               local ct_block = block[BLOCK_INDEXES.OP.E2]
               if ct_block.kind == "tuple_type" then
                  local ct: TupleType
                  ct = parse_type_list(state, ct_block, "casttype")
                  node.e2.casttype = ct
               else
                  node.e2.casttype = parse_type(state, ct_block)
               end
            end
         elseif op_info.op == "." or op_info.op == ":" then
            -- For dot/: operations, the right-hand side should be treated as an identifier
            node.e2 = new_node(state, block[BLOCK_INDEXES.OP.E2], "identifier")
            if not node.e2 then
               local dummy_block: Block = { kind = "identifier", y = block.y or 1, x = block.x or 1, tk = "", yend = block.yend or 1, xend = block.xend or 1 }
               node.e2 = new_node(state, dummy_block, "identifier")
            end
         else
            node.e2 = parse_expression(state, block[BLOCK_INDEXES.OP.E2])
            if not node.e2 then
               local dummy_block: Block = { kind = "error_block", y = block.y or 1, x = block.x or 1, tk = "", yend = block.yend or 1, xend = block.xend or 1 }
               node.e2 = new_node(state, dummy_block, "error_node")
            end
         end
      end
      if tracked then tracked.parsed = node end
      node.optional_chain = node.safe_navigation or
         ((op_info.op == "." or op_info.op == ":" or op_info.op == "@index" or op_info.op == "@funcall") and node.e1.optional_chain)
      return node
   end

   local node = new_node(state, block)
   if tracked then tracked.parsed = node end

   if kind == "conditional" then
      node.e1 = parse_expression(state, block[1]) or new_node(state, block, "error_node")
      node.e2 = parse_expression(state, block[2]) or new_node(state, block, "error_node")
      node.e3 = parse_expression(state, block[3]) or new_node(state, block, "error_node")
   elseif kind == "string" then
      node.conststr = string_contents(block.tk)
      node.is_longstring = reader.is_long_string(block)
   elseif kind == "number" or kind == "integer" then
      node.kind = kind as NodeKind
      local value, text = block_number_value(block)
      node.constnum = value
      local last = text:byte(-1)
      local prev = text:byte(-2)
      node.luajit_literal = ((last == 108 or last == 76) and (prev == 108 or prev == 76)) or last == 105 or last == 73
   elseif kind == "boolean" then
      node.kind = kind as NodeKind
   elseif kind == "identifier" then
      node.kind = "variable"
   elseif kind == "macro_var" then
      if not state.in_macro_quote then
         fail(state, block, "macro variables can only appear in macro quotes")
      end
      node.kind = "macro_var"
   elseif kind == "paren" then
      node.e1 = parse_expression(state, block[BLOCK_INDEXES.PAREN.EXP])
   elseif kind == "literal_table" then
      for _, item_block in ipairs(block) do
         local item_node = new_node(state, item_block, "literal_table_item")
         if item_node then
            if item_block.tk == "[" then
               item_node.key_parsed = "long"
               item_node.key = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY])
               item_node.value = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE])
            elseif item_block.tk == "..." then
               item_node.key_parsed = "implicit"
               item_node.key = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY])
               item_node.value = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE])
            else
               if item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY] and item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY].kind == "integer" then
                  item_node.key_parsed = "implicit"
                  item_node.key = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY])
                  item_node.value = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE])
               else
                  item_node.key_parsed = "short"
                  item_node.key = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.KEY])
                  if item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.TYPED_VALUE] then
                     item_node.itemtype = parse_type(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE])
                     item_node.value = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.TYPED_VALUE])
                  else
                     item_node.value = parse_expression(state, item_block[BLOCK_INDEXES.LITERAL_TABLE_ITEM.VALUE])
                  end
               end
            end
            table.insert(node, item_node)
         end
      end
   elseif kind == "function" then
      node.short_function = block[BLOCK_INDEXES.FUNCTION.SHORT] ~= nil
      local rets_block = block[BLOCK_INDEXES.FUNCTION.RETS]
      node.has_return_annotation = rets_block and rets_block.tk == ":"
      node.typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.FUNCTION.TYPEARGS])
      local args, min_arity = parse_argument_list(state, block[BLOCK_INDEXES.FUNCTION.ARGS])
      node.args = args
      if node.short_function then
         for _, argument in ipairs(args) do argument.short_function = true end
      end
      node.min_arity = min_arity
      local r = parse_type_list(state, block[BLOCK_INDEXES.FUNCTION.RETS], "rets")
      node.rets = r
      node.body = parse_statements(state, block[BLOCK_INDEXES.FUNCTION.BODY])
   elseif kind == "typeof_expression" then
      node.e1 = parse_expression(state, block[1]) or new_node(state, block, "error_node")
   elseif kind == "macro_invocation" then
      if state.in_local_macro then
         fail(state, block, "macro invocations cannot appear inside macro bodies")
      end
      -- Successful invocations are expanded by the reader before AST lowering.
      -- Failed expansions retain their original block and diagnostic. Lower
      -- them to the normal recovery node so keep_going/type-reporting clients
      -- can check the rest of the file without traversing an unexpanded macro.
      node.kind = "error_node"
   elseif kind == "macro_quote" then
      if state.in_macro_quote then
         fail(state, block, "cannot nest macro quotes")
      end
      if not block[BLOCK_INDEXES.MACRO_QUOTE.BLOCK] then
         return new_node(state, block, "literal_table")
      end
      local inner = block[BLOCK_INDEXES.MACRO_QUOTE.BLOCK]
      if state.compact_macro_quotes then
         local out = { "__teal_block(" }
         local has_splice = emit_quote(state, inner, out)
         local source = not has_splice and reader.source_text(inner)
         if source then
            out[#out + 1] = "," .. quote_string(source)
         end
         out[#out + 1] = ")"
         local quote = new_node(state, block, "macro_quote")
         quote.macro_quote_code = table.concat(out)
         return quote
      end
      state.in_macro_quote = true
      local res = block_to_constructor(state, inner)
      state.in_macro_quote = false
      return res
   end
   return node
end

local function new_type(state: ParseState, block: Block, typename: TypeName): Type
   return raw_type(state.filename, block.y, block.x, typename)
end

local function new_typedecl(state: ParseState, block: Block, def: FirstClassType): TypeDeclType
   local t = new_type(state, block, "typedecl") as TypeDeclType
   t.def = def
   if def.typename == "typeof" then t.is_typeof_alias = true end
   return t
end

local function set_declname(def: Type, declname: string)
   if def is GenericType then
      def = def.t
   end

   if def is RecordType or def is InterfaceType or def is EnumType then
      if not def.declname then
         def.declname = declname
      end
   end
end

local function parse_newtype(state: ParseState, block: Block): Node
   local node = new_node(state, block, "newtype")
   if not node then
      local dummy_block: Block = { kind = "newtype", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "newtype")
   end

   -- The block should contain the type definition
   if block[BLOCK_INDEXES.NEWTYPE.TYPEDECL] then
      local def_block = block[BLOCK_INDEXES.NEWTYPE.TYPEDECL]
      if def_block.kind == "typedecl" and def_block[BLOCK_INDEXES.TYPEDECL.TYPE] then
         -- This is a complex type like enum, record, etc.
         local inner_type = def_block[BLOCK_INDEXES.TYPEDECL.TYPE]
         local typename = inner_type.kind
         if typename as string == "enum" then
            local enum_type = new_type(state, inner_type, "enum") as EnumType
            enum_type.enumset = {}
            enum_type.value_comments = {}
            local pending_comments: {Block} = {}
            for _, value_block in ipairs(inner_type) do
               if value_block.kind == "comment" then
                  table.insert(pending_comments, value_block)
               elseif value_block and value_block.tk then
                  local value_str = value_block.tk
                  if value_block.kind == "string" then
                     value_str = string_contents(value_str)
                  elseif value_str:match('^".*"$') or value_str:match("^'.*'$") then
                     value_str = value_str:sub(2, -2)
                  end
                  enum_type.enumset[value_str] = true
                  local comments = extract_attached_comments(pending_comments, value_block)
                  if comments then
                     enum_type.value_comments[value_str] = comments
                  else
                     for i = #pending_comments, 1, -1 do
                        table.remove(pending_comments, i)
                     end
                  end
               end
            end
            node.newtype = new_typedecl(state, def_block, enum_type)
         else
            local type_node = parse_type(state, inner_type)
            if type_node then
               node.newtype = new_typedecl(state, def_block, type_node as FirstClassType)
               if type_node.typename == "nominal" then
                  node.newtype.is_alias = true
               elseif type_node.typename == "generic" then
                  local deft = (type_node as GenericType).t
                  if deft and deft.typename == "nominal" then
                     node.newtype.is_alias = true
                  end
               end
            end
         end
      else
         local type_node = parse_type(state, def_block)
         if type_node then
            node.newtype = new_typedecl(state, block, type_node as FirstClassType)
            if type_node.typename == "nominal" then
               node.newtype.is_alias = true
            elseif type_node.typename == "generic" then
               local deft = (type_node as GenericType).t
               if deft and deft.typename == "nominal" then
                  node.newtype.is_alias = true
               end
            end
         end
      end
   end

   if not node.newtype then
      -- Allocate the recovery type only when the declaration is incomplete.
      node.newtype = new_typedecl(state, block, new_type(state, block, "any") as FirstClassType)
   end
   return node
end

local type ParseFn = function(state: ParseState, block: Block): Node
local parse_fns: {string: ParseFn} = {}

parse_fns.local_declaration = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   node.vars = parse_variable_list(state, block[BLOCK_INDEXES.LOCAL_DECLARATION.VARS], false)
   node.lj_const = block[BLOCK_INDEXES.LOCAL_DECLARATION.CONST] ~= nil
   if node.lj_const then
      for _, var in ipairs(node.vars) do
         var.attribute = "const"
         var.lj_const = true
      end
   end

   if node.vars then
      for _, var_node in ipairs(node.vars) do
         if var_node.kind == "variable" then
            var_node.is_lvalue = true
         elseif var_node.kind == "op" and var_node.op and (var_node.op.op == "@index" or var_node.op.op == ".") then
            var_node.is_lvalue = true
         end
      end
   end
   local next_child = BLOCK_INDEXES.LOCAL_DECLARATION.DECL
   if block[next_child] and block[next_child].kind == "tuple_type" then
      local dt: TupleType
      dt = parse_type_list(state, block[next_child], "decltuple")
      node.decltuple = dt
      next_child = BLOCK_INDEXES.LOCAL_DECLARATION.EXPS
   else
      local dummy_block: Block = { kind = "tuple_type", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      dummy_block[1] = { kind = "type_list", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      local dt: TupleType
      dt = parse_type_list(state, dummy_block, "decltuple")
      node.decltuple = dt
      -- After handling decltuple, proceed to read the expression list (if any)
      next_child = BLOCK_INDEXES.LOCAL_DECLARATION.EXPS
   end
   if block[next_child] and block[next_child].kind == "expression_list" then
      node.exps = parse_expression_list(state, block[next_child])
   end
   return node
end
parse_fns.global_declaration = parse_fns.local_declaration

parse_fns.assignment = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   node.vars = parse_variable_list(state, block[BLOCK_INDEXES.ASSIGNMENT.VARS], true)
   if block[BLOCK_INDEXES.ASSIGNMENT.EXPS] and block[BLOCK_INDEXES.ASSIGNMENT.EXPS].kind == "expression_list" then
      node.exps = parse_expression_list(state, block[BLOCK_INDEXES.ASSIGNMENT.EXPS])
   end

   local operator = block[BLOCK_INDEXES.ASSIGNMENT.OPERATOR]
   if operator then
      node.compound = operator.tk:sub(1, -2)
   end
   if node.compound and node.exps and node.exps[1] then
      local rhs = node.exps[1]
      node.exps[1] = setmetatable({
         kind = "op", f = rhs.f, y = rhs.y, x = rhs.x, yend = rhs.yend, xend = rhs.xend,
         op = ast.operator(node, 2, node.compound),
         e1 = node.vars[1], e2 = rhs, compound_value = true,
      } as Node, node_mt)
   end
   if node.vars then
      for _, var_node in ipairs(node.vars) do
         if var_node.optional_chain and #node.vars > 1 then
            fail(state, block, "optional assignment requires a single target")
         end
         if var_node.kind == "variable" then
            var_node.is_lvalue = true
         elseif var_node.kind == "op" and var_node.op and (var_node.op.op == "@index" or var_node.op.op == ".") then
            var_node.is_lvalue = true
         end
      end
   end
   return node
end

parse_fns["if"] = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)

   node.if_blocks = {}

   for i, if_block_block in ipairs(block) do
      local if_block_node = new_node(state, if_block_block, "if_block")
      if not if_block_node then
         fail(state, if_block_block, "invalid if block")
      else
         if_block_node.if_parent = node
         if_block_node.if_block_n = i

         local cond = if_block_block[BLOCK_INDEXES.IF_BLOCK.COND]
         local body = if_block_block[BLOCK_INDEXES.IF_BLOCK.BODY]

         if cond then
            -- if or elseif (has expression and statements)
            if_block_node.exp = parse_expression(state, cond)
            if not if_block_node.exp then
               fail(state, cond, "invalid condition expression")
            end
         end

         if_block_node.body = parse_statements(state, body)

         if not if_block_node.body then
            fail(state, if_block_block, "invalid block body")
         end

         table.insert(node.if_blocks, if_block_node)
      end
   end

   if #node.if_blocks == 0 then
      fail(state, block, "if statement has no blocks")
   end

   return node
end

parse_fns["while"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block)
   if not node then
      local dummy_block: Block = { kind = "while", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "while")
   end

   if not block[BLOCK_INDEXES.WHILE.COND] then
      fail(state, block, "while statement missing condition")
      return node
   end
   if not block[BLOCK_INDEXES.WHILE.BODY] then
      fail(state, block, "while statement missing body")
      return node
   end

   node.exp = parse_expression(state, block[BLOCK_INDEXES.WHILE.COND])
   if not node.exp then
      fail(state, block[BLOCK_INDEXES.WHILE.COND], "invalid while condition")
   end

   node.body = parse_statements(state, block[BLOCK_INDEXES.WHILE.BODY])
   if not node.body then
      fail(state, block[BLOCK_INDEXES.WHILE.BODY], "invalid while body")
   end

   return node
end

parse_fns.fornum = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)

   node.var = new_node(state, block[BLOCK_INDEXES.FORNUM.VAR], "identifier")

   node.from = parse_expression(state, block[BLOCK_INDEXES.FORNUM.FROM]) or new_node(state, block, "error_node")
   node.to = parse_expression(state, block[BLOCK_INDEXES.FORNUM.TO]) or new_node(state, block, "error_node")

   if block[BLOCK_INDEXES.FORNUM.STEP] then
      node.step = parse_expression(state, block[BLOCK_INDEXES.FORNUM.STEP])
   end

   node.body = parse_statements(state, block[BLOCK_INDEXES.FORNUM.BODY])

   return node
end

parse_fns["forin"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block, "forin")
   if not node then
      local dummy_block: Block = { kind = "forin", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "forin")
   end
   node.vars = parse_variable_list(state, block[BLOCK_INDEXES.FORIN.VARS], false)
   node.exps = parse_expression_list(state, block[BLOCK_INDEXES.FORIN.EXPS])
   if node.exps and #node.exps < 1 then
      fail(state, block[BLOCK_INDEXES.FORIN.EXPS], "missing iterator expression in generic for")
   elseif node.exps and #node.exps > 3 then
      fail(state, block[BLOCK_INDEXES.FORIN.EXPS], "too many expressions in generic for")
   end
   node.body = parse_statements(state, block[BLOCK_INDEXES.FORIN.BODY])
   return node
end

parse_fns["repeat"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block)
   if not node then
      local dummy_block: Block = { kind = "repeat", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "repeat")
   end
   node.body = parse_statements(state, block[BLOCK_INDEXES.REPEAT.BODY])
   if node.body then
      node.body.is_repeat = true
   end
   node.exp = parse_expression(state, block[BLOCK_INDEXES.REPEAT.COND]) or new_node(state, block, "error_node")
   return node
end

parse_fns["do"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block)
   if not node then
      local dummy_block: Block = { kind = "do", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "do")
   end
   node.body = parse_statements(state, block[BLOCK_INDEXES.DO.BODY])
   return node
end

parse_fns["return"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block)
   if not node then
      local dummy_block: Block = { kind = "return", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "return")
   end
   node.exps = parse_expression_list(state, block[BLOCK_INDEXES.RETURN.EXPS])
   return node
end

parse_fns["continue"] = function(state: ParseState, block: Block): Node
   return new_node(state, block)
end

parse_fns["break"] = function(state: ParseState, block: Block): Node
   return new_node(state, block)
end

parse_fns["goto"] = function(state: ParseState, block: Block): Node
   local node = new_node(state, block)
   if not node then
      local dummy_block: Block = { kind = "goto", y = 1, x = 1, tk = "", yend = 1, xend = 1 }
      node = new_node(state, dummy_block, "goto")
   end
   if block[BLOCK_INDEXES.GOTO.LABEL] then
      node.label = block[BLOCK_INDEXES.GOTO.LABEL].tk
   end
   return node
end

parse_fns.label = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   if block[BLOCK_INDEXES.LABEL.NAME] then
      node.label = block[BLOCK_INDEXES.LABEL.NAME].tk
   end
   return node
end

parse_fns.local_function = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block, "local_function")
   node.lj_const = block[BLOCK_INDEXES.LOCAL_FUNCTION.CONST] ~= nil

   if not block[BLOCK_INDEXES.LOCAL_FUNCTION.NAME] then
      fail(state, block, "local function missing name")
      return node
   end
   if not block[BLOCK_INDEXES.LOCAL_FUNCTION.ARGS] then
      fail(state, block, "local function missing argument list")
      return node
   end
   if not block[BLOCK_INDEXES.LOCAL_FUNCTION.BODY] then
      fail(state, block, "local function missing body")
      return node
   end

   node.name = new_node(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.NAME], "identifier")
   if not node.name then
      fail(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.NAME], "invalid function name")
      return node
   end

   node.typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.TYPEARGS])
   local args, min_arity = parse_argument_list(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.ARGS])
   node.args = args
   node.min_arity = min_arity
   local r: TupleType
   r = parse_type_list(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.RETS], "rets")
   node.rets = r
   node.body = parse_statements(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.BODY])

   if not node.body then
      fail(state, block[BLOCK_INDEXES.LOCAL_FUNCTION.BODY], "invalid function body")
   end

   return node
end

parse_fns.local_macro = function(state: ParseState, block: Block): Node
   assert(block)
   if not block[BLOCK_INDEXES.LOCAL_MACRO.NAME] then
      fail(state, block, "local macro missing name")
      return
   end
   if not block[BLOCK_INDEXES.LOCAL_MACRO.ARGS] then
      fail(state, block, "local macro missing argument list")
      return
   end
   if not block[BLOCK_INDEXES.LOCAL_MACRO.BODY] then
      fail(state, block, "local macro missing body")
      return
   end

   local name_node = new_node(state, block[BLOCK_INDEXES.LOCAL_MACRO.NAME], "identifier")
   local typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.LOCAL_MACRO.TYPEARGS])
   local args, min_arity = parse_argument_list(state, block[BLOCK_INDEXES.LOCAL_MACRO.ARGS])
   local r: TupleType
   r = parse_type_list(state, block[BLOCK_INDEXES.LOCAL_MACRO.RETS], "rets")
   local prev_local = state.in_local_macro
   local prev_quote = state.in_macro_quote
   state.in_local_macro = true
   state.in_macro_quote = false
   local body_stmts = parse_statements(state, block[BLOCK_INDEXES.LOCAL_MACRO.BODY])
   state.in_local_macro = prev_local
   state.in_macro_quote = prev_quote
   local fn = new_node(state, block, "local_function")
   fn.name = name_node
   fn.typeargs = typeargs
   fn.args = args
   fn.min_arity = min_arity
   fn.rets = r
   fn.body = body_stmts
   fn[1] = body_stmts[1]
   return fn
end

parse_fns.global_macro = parse_fns.local_macro

function block_to_constructor(state: ParseState, block: Block): Node
   if not block then return nil end

   if block.kind == "macro_invocation" then
      fail(state, block, "macro invocations cannot appear inside macro quotes")
      return new_node(state, block, "error_node")
   end

   if block.kind == "macro_var" then
      local call = new_node(state, block, "op")
      call.tk = nil
      call.op = {
         y = block.y,
         x = block.x,
         arity = 2,
         op = "@funcall",
         prec = precedences[2]["@funcall"],
      }
      call.e1 = new_node(state, block, "variable")
      call.e1.tk = "clone"
      call.e2 = new_node(state, block, "expression_list")
      call.e2[1] = new_node(state, block[BLOCK_INDEXES.MACRO_VAR.NAME], "variable")
      call.e2[1].tk = block[BLOCK_INDEXES.MACRO_VAR.NAME] and block[BLOCK_INDEXES.MACRO_VAR.NAME].tk or ""
      call.e2[2] = new_node(state, block, "string")
      call.e2[2].tk = string.format("%q", call.e2[1].tk)
      return call
   end

   local function add_string_field(tbl: Node, owner: Block, keyname: string, value: string)
      local it = new_node(state, owner, "literal_table_item")
      it.key_parsed = "short"
      it.key = new_node(state, owner, "identifier")
      it.key.tk = string.format("%q", keyname)
      it.value = new_node(state, owner, "string")
      it.value.tk = string.format("%q", value)
      it.value.conststr = value
      table.insert(tbl, it)
   end

   local function add_number_field(tbl: Node, owner: Block, keyname: string, value: number)
      local it = new_node(state, owner, "literal_table_item")
      it.key_parsed = "short"
      it.key = new_node(state, owner, "identifier")
      it.key.tk = string.format("%q", keyname)
      it.value = new_node(state, owner, "number")
      it.value.tk = tostring(value)
      it.value.constnum = value
      table.insert(tbl, it)
   end

   local node = new_node(state, block, "literal_table")
   if not node.yend then
      node.yend = block.yend or block.y
   end

   add_string_field(node, block, "kind", block.kind)

   if block.tk and block.tk ~= "" then
      add_string_field(node, block, "tk", block.tk)
   end

   if block.y then
      add_number_field(node, block, "y", block.y)
   end
   if block.x then
      add_number_field(node, block, "x", block.x)
   end
   if block.yend then
      add_number_field(node, block, "yend", block.yend)
   end
   if block.xend then
      add_number_field(node, block, "xend", block.xend)
   end

   local numeric_keys: {integer} = {}
   for k, v in pairs(block as {string|integer:any}) do
      if k is integer and v and v is Block then
         table.insert(numeric_keys, k)
      end
   end
   table.sort(numeric_keys)
   for _, i in ipairs(numeric_keys) do
      local child = block[i]
      local item = new_node(state, child, "literal_table_item")
      item.key_parsed = "long"
      item.key = new_node(state, child, "integer")
      item.key.tk = tostring(i)
      item.key.constnum = i
      item.value = block_to_constructor(state, child)
      table.insert(node, item)
   end

   return node
end

parse_fns.macro_var = function(state: ParseState, block: Block): Node
   assert(block)
   if not state.in_macro_quote then
      fail(state, block, "macro variables can only appear in macro quotes")
      return
   end
   local node = new_node(state, block, "macro_var")
   if block[BLOCK_INDEXES.MACRO_VAR.NAME] then
      node.name = new_node(state, block[BLOCK_INDEXES.MACRO_VAR.NAME], "identifier")
   end
   return node
end

parse_fns.global_function = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block, "global_function")

   if not block[BLOCK_INDEXES.GLOBAL_FUNCTION.NAME] then
      fail(state, block, "global function missing name")
      return node
   end
   if not block[BLOCK_INDEXES.GLOBAL_FUNCTION.ARGS] then
      fail(state, block, "global function missing argument list")
      return node
   end
   if not block[BLOCK_INDEXES.GLOBAL_FUNCTION.BODY] then
      fail(state, block, "global function missing body")
      return node
   end

   node.name = new_node(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.NAME], "identifier")
   if not node.name then
      fail(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.NAME], "invalid function name")
      return node
   end

   node.typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.TYPEARGS])
   node.has_return_annotation = block[BLOCK_INDEXES.GLOBAL_FUNCTION.RETS] and block[BLOCK_INDEXES.GLOBAL_FUNCTION.RETS].tk == ":"
   local args, min_arity = parse_argument_list(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.ARGS])
   node.args = args
   node.min_arity = min_arity
   local r: TupleType
   r = parse_type_list(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.RETS], "rets")
   node.rets = r
   node.body = parse_statements(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.BODY])

   if not node.body then
      fail(state, block[BLOCK_INDEXES.GLOBAL_FUNCTION.BODY], "invalid function body")
   end

   return node
end

parse_fns.record_function = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block, "record_function")
   if node then
      node.tk = "function"
   end

   if not block[BLOCK_INDEXES.RECORD_FUNCTION.OWNER] then
      fail(state, block, "record function missing owner")
      return node
   end
   if not block[BLOCK_INDEXES.RECORD_FUNCTION.NAME] then
      local gblock: Block = {
         f = block.f,
         kind = "global_function",
         tk = block.tk,
         y = block.y,
         x = block.x,
         yend = block.yend,
         xend = block.xend,
         [BLOCK_INDEXES.GLOBAL_FUNCTION.NAME] = block[BLOCK_INDEXES.RECORD_FUNCTION.OWNER],
         [BLOCK_INDEXES.GLOBAL_FUNCTION.TYPEARGS] = block[BLOCK_INDEXES.RECORD_FUNCTION.TYPEARGS],
         [BLOCK_INDEXES.GLOBAL_FUNCTION.ARGS] = block[BLOCK_INDEXES.RECORD_FUNCTION.ARGS],
         [BLOCK_INDEXES.GLOBAL_FUNCTION.RETS] = block[BLOCK_INDEXES.RECORD_FUNCTION.RETS],
         [BLOCK_INDEXES.GLOBAL_FUNCTION.BODY] = block[BLOCK_INDEXES.RECORD_FUNCTION.BODY],
      }
      local gnode = parse_fns.global_function(state, gblock)
      gnode.implicit_global_function = true
      return gnode
   end
   if not block[BLOCK_INDEXES.RECORD_FUNCTION.ARGS] then
      fail(state, block, "record function missing argument list")
      return node
   end
   if not block[BLOCK_INDEXES.RECORD_FUNCTION.BODY] then
      fail(state, block, "record function missing body")
      return node
   end

   local owner_block = block[BLOCK_INDEXES.RECORD_FUNCTION.OWNER]
   local name_block = block[BLOCK_INDEXES.RECORD_FUNCTION.NAME]

   node.fn_owner = parse_expression(state, owner_block)
   if not node.fn_owner then
      fail(state, owner_block, "invalid function owner")
      return node
   end

   -- the leftmost identifier represents the record type name
   local left = node.fn_owner
   while left.kind == "op" and left.op.op == "." do
      left = left.e1
   end
   if left and left.kind == "variable" then
      left.kind = "type_identifier"
   end

   node.name = new_node(state, name_block, "identifier")
   if not node.name then
      fail(state, name_block, "invalid function name")
      return node
   end

   node.typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.RECORD_FUNCTION.TYPEARGS])
   node.has_return_annotation = block[BLOCK_INDEXES.RECORD_FUNCTION.RETS] and block[BLOCK_INDEXES.RECORD_FUNCTION.RETS].tk == ":"

   node.is_method = block.tk == ":"
   local args, min_arity = parse_argument_list(state, block[BLOCK_INDEXES.RECORD_FUNCTION.ARGS])
   node.args = args
   node.min_arity = min_arity
   if node.is_method and node.args then
      local self_node = new_node(state, block[BLOCK_INDEXES.RECORD_FUNCTION.ARGS], "identifier")
      if self_node then
         self_node.tk = "self"
         self_node.is_self = true
         table.insert(node.args, 1, self_node)
         node.min_arity = node.min_arity + 1
      end
   end
   local r: TupleType
   r = parse_type_list(state, block[BLOCK_INDEXES.RECORD_FUNCTION.RETS], "rets")
   node.rets = r
   node.body = parse_statements(state, block[BLOCK_INDEXES.RECORD_FUNCTION.BODY])

   if not node.body then
      fail(state, block[BLOCK_INDEXES.RECORD_FUNCTION.BODY], "invalid function body")
   end

   return node
end

parse_fns.pragma = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   if block[BLOCK_INDEXES.PRAGMA.KEY] then
      node.pkey = block[BLOCK_INDEXES.PRAGMA.KEY].tk
   end
   if block[BLOCK_INDEXES.PRAGMA.VALUE] then
      node.pvalue = block[BLOCK_INDEXES.PRAGMA.VALUE].tk
   end
   return node
end

parse_fns.local_type = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   if block[BLOCK_INDEXES.LOCAL_TYPE.VAR] then
      node.var = new_node(state, block[BLOCK_INDEXES.LOCAL_TYPE.VAR])
   end
   if block[BLOCK_INDEXES.LOCAL_TYPE.VALUE] then
      if block[BLOCK_INDEXES.LOCAL_TYPE.VALUE].kind == "newtype" then
         node.value = parse_newtype(state, block[BLOCK_INDEXES.LOCAL_TYPE.VALUE])
         if node.value and node.value.newtype and node.var and node.var.tk then
            local def = node.value.newtype.def
            if def and def is GenericType and def.t.typename == "generic" then
               fail(state, block[BLOCK_INDEXES.LOCAL_TYPE.VALUE], "cannot declare type arguments twice in type declaration")
            end
            set_declname(node.value.newtype.def, node.var.tk)
         end
      else
         node.value = parse_expression(state, block[BLOCK_INDEXES.LOCAL_TYPE.VALUE])
      end
   end
   return node
end
parse_fns.global_type = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block)
   if block[BLOCK_INDEXES.GLOBAL_TYPE.VAR] then
      node.var = new_node(state, block[BLOCK_INDEXES.GLOBAL_TYPE.VAR])
   end
   if block[BLOCK_INDEXES.GLOBAL_TYPE.VALUE] then
      if block[BLOCK_INDEXES.GLOBAL_TYPE.VALUE].kind == "newtype" then
         node.value = parse_newtype(state, block[BLOCK_INDEXES.GLOBAL_TYPE.VALUE])
         if node.value and node.value.newtype and node.var and node.var.tk then
            local def = node.value.newtype.def
            if def and def.typename == "generic" and (def as GenericType).t and (def as GenericType).t.typename == "generic" then
               fail(state, block[BLOCK_INDEXES.GLOBAL_TYPE.VALUE], "cannot declare type arguments twice in type declaration")
            end
            set_declname(node.value.newtype.def, node.var.tk)
         end
      else
         node.value = parse_expression(state, block[BLOCK_INDEXES.GLOBAL_TYPE.VALUE])
      end
   end
   return node
end
parse_fns.interface = function(state: ParseState, block: Block): Node
   assert(block)
   return new_node(state, block)
end
parse_fns.local_macroexp = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block, "local_macroexp")

   if block[BLOCK_INDEXES.LOCAL_MACROEXP.NAME] then
      node.name = new_node(state, block[BLOCK_INDEXES.LOCAL_MACROEXP.NAME], "identifier")
   end

   if block[BLOCK_INDEXES.LOCAL_MACROEXP.EXP] then
      node.macrodef = parse_fns.macroexp(state, block[BLOCK_INDEXES.LOCAL_MACROEXP.EXP])
   end

   return node
end
parse_fns.macroexp = function(state: ParseState, block: Block): Node
   assert(block)
   local node = new_node(state, block, "macroexp")

   local idx = 1
   if block[idx] and block[idx].kind == "type_list" then
      node.typeargs = parse_typeargs_if_any(state, block[idx])
      idx = idx + 1
   end

   node.args, node.min_arity = parse_argument_list(state, block[idx])
   local r: TupleType
   r = parse_type_list(state, block[idx + 1], "rets")
   node.rets = r
   node.exp = parse_expression(state, block[idx + 2]) or new_node(state, block, "error_node")

   return node
end




parse_block = function(state: ParseState, block: Block): Node
   if not block then return nil end

   local kind = block.kind as string
   if kind == "statements" then
      return parse_statements(state, block)
   end
   local f = parse_fns[block.kind]
   if f then
      return f(state, block)
   else
      return parse_expression(state, block)
   end
end

local function new_parse_state(input: Block, filename: string, parse_lang?: ParseLang, compact_macro_quotes?: boolean): ParseState
   return {
      block = input,
      errs = {},
      filename = filename,
      end_alignment_hint = nil,
      required_modules = {},
      parse_lang = parse_lang or "tl",
      in_local_macro = false,
      in_macro_quote = false,
      compact_macro_quotes = compact_macro_quotes or false,
   }
end

function ast.lower_block(input: Block): Node
   local state = new_parse_state(input, input.f or "@macro")
   local node = parse_block(state, input)
   if #state.errs > 0 then
      error(state.errs[1].msg, 0)
   end
   return node
end

local function parse_root(input: Block, filename: string, parse_lang: ParseLang, compact_macro_quotes: boolean, sites?: reader.MacroExpansions, expansions?: ast.MacroExpansions): types.Node, {Error}, {string}
   filename = filename or "input"
   if not input then
      return nil, {{ filename = filename, y = 1, x = 1, msg = "input is nil" }}, {}
   end

   local state = new_parse_state(input, filename, parse_lang, compact_macro_quotes)
   -- Keep the nodes the checker will lower, including each statement of a
   -- spliced sequence. A surrounding macro can also consume an argument
   -- without emitting it, in which case only its expanded syntax survives.
   if expansions and sites and next(sites) then
      state.expansion_nodes = {}
      for _, row in pairs(sites) do
         for _, site in pairs(row) do
            if site.kind == "statements" then
               for _, child in ipairs(site) do state.expansion_nodes[child] = {} end
            else
               state.expansion_nodes[site] = {}
            end
         end
      end
   end
   local nodes = parse_statements(state, input, true)
   if state.expansion_nodes and #state.errs == 0 then
      local preview_state = new_parse_state(input, filename, parse_lang, compact_macro_quotes)
      for y, row in pairs(sites) do
         local results: {integer:Node} = {}
         expansions[y] = results
         for x, site in pairs(row) do
            if site.kind == "statements" then
               local seq = new_node(state, site)
               for _, child in ipairs(site) do
                  if child.kind ~= "comment" and child.kind ~= ";" then
                     table.insert(seq, state.expansion_nodes[child].parsed or parse_block(preview_state, child))
                  end
               end
               results[x] = seq
            else
               results[x] = state.expansion_nodes[site].parsed or parse_block(preview_state, site)
            end
         end
      end
   end

   errors.clear_redundant_errors(state.errs)
   return nodes, state.errs, state.required_modules
end

function ast.parse_blocks(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   return parse_root(input, filename, parse_lang, false)
end

function ast.parse_macro(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   return parse_root(input, filename, parse_lang, true)
end

function ast.parse(input: Block, filename: string, parse_lang?: ParseLang): types.Node, {Error}, {string}
   return ast.parse_blocks(input, filename, parse_lang)
end

function ast.parse_program_block(input: Block, filename: string, parse_lang?: ParseLang, sites?: reader.MacroExpansions, expansions?: ast.MacroExpansions): types.Node, {Error}, {string}
   return parse_root(input, filename, parse_lang, false, sites, expansions)
end

local function new_generic(state: ParseState, block: Block, typeargs: {TypeArgType}, typ: FirstOrderType): GenericType
   local gt = new_type(state, block, "generic") as GenericType
   gt.typeargs = typeargs
   gt.t = typ
   return gt
end

local function new_tuple(state: ParseState, block: Block, typelist?: {Type}, is_va?: boolean): TupleType, {Type}
   local t = new_type(state, block, "tuple") as TupleType
   t.is_va = is_va
   t.tuple = typelist or {}
   return t, t.tuple
end

local function new_nominal(state: ParseState, block: Block, name?: string): NominalType
   local t = new_type(state, block, "nominal") as NominalType
   if name then
      t.names = { name }
   end
   return t
end

local parse_base_type: function(state: ParseState, block: Block): FirstClassType
local parse_simple_type_or_nominal: function(state: ParseState, block: Block): FirstOrderType
local parse_function_type: function(state: ParseState, block: Block): FunctionType
local parse_record_like_type: function(state: ParseState, block: Block, typename: string): RecordLikeType
local parse_where_clause: function(state: ParseState, block: Block, def: RecordLikeType): Node

parse_typeargs_if_any = function(state: ParseState, block: Block): {TypeArgType}
   if not block or block.kind ~= "type_list" then -- Ensure block exists and is a typelist
      return nil
   end

   local out: {TypeArgType} = {}

for index, ta_block_item in ipairs(block) do
   if ta_block_item.kind == "typeargs" then
      local ta = new_type(state, ta_block_item, "typearg") as TypeArgType
      if ta_block_item.tk == "..." then
         ta.is_pack = true
         if index ~= #block then
            fail(state, ta_block_item, "Put the type pack last in the type parameter list.")
         end
      end
      local ok = true

      local name_block = ta_block_item[BLOCK_INDEXES.TYPEARG.NAME]
      if name_block and name_block.kind == "identifier" then
         ta.typearg = name_block.tk
      else
         fail(state, ta_block_item, "expected type argument name")
         ok = false
      end

      if ok then
         local constraint_block = ta_block_item[BLOCK_INDEXES.TYPEARG.CONSTRAINT]
         if constraint_block then -- Constraint is optional
            local constraint_type = parse_type(state, constraint_block)
            if constraint_type then
               ta.constraint = constraint_type
            else
               fail(state, constraint_block, "invalid type constraint")
               -- Potentially skip constraint or handle error
            end
         end

         table.insert(out, ta)
      end
   end
end

   return out
end

parse_function_type = function(state: ParseState, block: Block): FunctionType
   local typ = new_type(state, block, "function") as FunctionType

   local args, maybemet, min_arity, opt_args = parse_type_list(state, block[BLOCK_INDEXES.FUNCTION_TYPE.ARGS], "decltuple")
   typ.args = args
   typ.maybe_method = maybemet
   typ.min_arity = min_arity
   typ.opt_args = opt_args
   local rets: TupleType
   rets = parse_type_list(state, block[BLOCK_INDEXES.FUNCTION_TYPE.RETS], "rets")
   typ.rets = rets
   typ.is_method = false

   if block[BLOCK_INDEXES.FUNCTION_TYPE.MACROEXP] then
      typ.macroexp = parse_fns.macroexp(state, block[BLOCK_INDEXES.FUNCTION_TYPE.MACROEXP])
   end

   return typ
end

parse_where_clause = function(state: ParseState, block: Block, def: RecordLikeType): Node
   local node = new_node(state, block, "macroexp")
   node.is_method = true
   node.args = new_node(state, block[BLOCK_INDEXES.MACROEXP.ARGS] or block, "argument_list")
   node.args[1] = new_node(state, block[BLOCK_INDEXES.MACROEXP.ARGS] and block[BLOCK_INDEXES.MACROEXP.ARGS][1] or block, "argument")
   node.args[1].tk = "self"
   local selftype = new_type(state, block, "self") as SelfType
   selftype.display_type = def
   node.args[1].argtype = selftype
   node.min_arity = 1
   local ret_tuple = new_tuple(state, block, { new_type(state, block, "boolean") })
   node.rets = ret_tuple
   node.exp = parse_expression(state, block[BLOCK_INDEXES.MACROEXP.EXP])
   return node
end

local metamethod_names: {string:boolean} = {
   ["__add"] = true,
   ["__sub"] = true,
   ["__mul"] = true,
   ["__div"] = true,
   ["__mod"] = true,
   ["__pow"] = true,
   ["__unm"] = true,
   ["__idiv"] = true,
   ["__band"] = true,
   ["__bor"] = true,
   ["__bxor"] = true,
   ["__bnot"] = true,
   ["__shl"] = true,
   ["__shr"] = true,
   ["__concat"] = true,
   ["__len"] = true,
   ["__eq"] = true,
   ["__lt"] = true,
   ["__le"] = true,
   ["__index"] = true,
   ["__newindex"] = true,
   ["__call"] = true,
   ["__tostring"] = true,
   ["__pairs"] = true,
   ["__gc"] = true,
   ["__close"] = true,
   ["__is"] = true,
}

local function store_field_in_record(state: ParseState, block: Block, name: string, newt: Type, def: RecordLikeType, meta: boolean, comments?: {Comment})
   local fields: {string: Type}
   local order: {string}
   local field_comments: {string: {{Comment}}}
   local field_locations: {string: Where}
   if meta then
      if not def.meta_fields then
         def.meta_fields = {}
         def.meta_field_order = {}
      end
      fields = def.meta_fields
      order = def.meta_field_order
      field_comments = def.meta_field_comments
      field_locations = def.meta_field_locations
      if not field_comments then
         field_comments = {}
         def.meta_field_comments = field_comments
      end
      if not field_locations then
         field_locations = {}
         def.meta_field_locations = field_locations
      end
   else
      if not def.field_comments then
         def.field_comments = {}
      end
      fields = def.fields
      order = def.field_order
      field_comments = def.field_comments
      field_locations = def.field_locations
      if not field_locations then
         field_locations = {}
         def.field_locations = field_locations
      end
   end

   if comments and not field_comments then
      field_comments = {}
      if meta then
         def.meta_field_comments = field_comments
      else
         def.field_comments = field_comments
      end
   end

   if not fields[name] then
      if newt is TypeDeclType then
         set_declname(newt.def, name)
      end
      fields[name] = newt
      field_locations[name] = { f = state.filename, y = block.y, x = block.x }
      field_comments[name] = field_comments[name] or {}
      if comments then
         field_comments[name] = {comments}
      end
      table.insert(order, name)
      return
   end

   local oldt = fields[name]
   local function basetype(t: Type): Type
      if t is GenericType then
         return t.t
      else
         return t
      end
   end
   local oldf = basetype(oldt)
   local newf = basetype(newt)

   local function store_comment_for_poly(poly: PolyType)
      if not field_comments then
         return
      end
      if comments then
         if not field_comments[name] then
            field_comments[name] = {}
         end
         while #field_comments[name] < (#poly.types - 1) do
            table.insert(field_comments[name], {})
         end
         table.insert(field_comments[name], comments)
      elseif field_comments and field_comments[name] then
         table.insert(field_comments[name], {})
      end
   end

   if newf is FunctionType then
      if oldf is FunctionType then
         local p = new_type(state, block, "poly") as PolyType
         p.types = { oldt as FunctionType, newt as FunctionType }
         fields[name] = p
         store_comment_for_poly(p)
      elseif oldt is PolyType then
         table.insert((oldt as PolyType).types, newt as FunctionType)
         store_comment_for_poly(oldt as PolyType)
      else
         fail(state, block, "attempt to redeclare field '" .. name .. "' (only functions can be overloaded)")
      end
   else
      fail(state, block, "attempt to redeclare field '" .. name .. "' (only functions can be overloaded)")
   end
end

parse_record_like_type = function(state: ParseState, block: Block, typename: string): RecordLikeType
   local decl = new_type(state, block, typename as TypeName) as RecordLikeType
   decl.fields = {}
   decl.field_order = {}
   decl.field_comments = {}
   decl.meta_field_comments = {}

   if typename == "interface" then
      decl.interface_list = {}
   end

   if block[BLOCK_INDEXES.RECORD.ARRAY_TYPE] then
      if block[BLOCK_INDEXES.RECORD.ARRAY_TYPE].kind == "array_type" then
         local atype = parse_base_type(state, block[BLOCK_INDEXES.RECORD.ARRAY_TYPE]) as ArrayType
         decl.elements = atype.elements
         decl.interface_list = { atype }
      elseif block[BLOCK_INDEXES.RECORD.ARRAY_TYPE].kind == "type_list" then
         local atype = parse_base_type(state, block[BLOCK_INDEXES.RECORD.ARRAY_TYPE]) as TupleTableType
         decl.types = atype.types
         decl.interface_list = { atype }
      end
   end

   if block[BLOCK_INDEXES.RECORD.INTERFACES] and block[BLOCK_INDEXES.RECORD.INTERFACES].kind == "interface_list" then
      decl.interface_list = decl.interface_list or {}
      for _, iface in ipairs(block[BLOCK_INDEXES.RECORD.INTERFACES]) do
         table.insert(decl.interface_list, parse_type(state, iface) as ArrayType | NominalType)
      end
   end

   local userdata_seen = false
   for _, child in ipairs(block) do
      if child.kind == "userdata" then
         if userdata_seen then
            fail(state, child, "duplicated 'userdata' declaration")
         end
         decl.is_userdata = true
         userdata_seen = true
      end
   end

   local function parse_field_list(list_block: Block, meta: boolean)
      if not list_block then return end
      local pending_field_comments: {Block} = {}
      for _, fld in ipairs(list_block) do
         if fld.kind == "comment" then
            table.insert(pending_field_comments, fld)
         elseif fld.kind == "record_field" then
            local name_node = fld[BLOCK_INDEXES.RECORD_FIELD.NAME]
            local comments = extract_attached_comments(pending_field_comments, name_node or fld)
            local field_name: string
            if name_node and name_node.kind == "string" then
               field_name = string_contents(name_node.tk) or ""
            else
               field_name = name_node and name_node.tk or ""
            end
            if meta and not metamethod_names[field_name] then
               fail(state, name_node or fld, "not a valid metamethod: " .. field_name)
            end
            local t = parse_type(state, fld[BLOCK_INDEXES.RECORD_FIELD.TYPE])
            if t is FunctionType and t.maybe_method then
               t.is_method = true
            end
            store_field_in_record(state, name_node or fld, field_name, t, decl, meta, comments)
            for i = #pending_field_comments, 1, -1 do
               table.remove(pending_field_comments, i)
            end
         elseif fld.kind == "local_type" then
            local target = fld[BLOCK_INDEXES.LOCAL_TYPE.VAR] or fld
            local comments = extract_attached_comments(pending_field_comments, target)
            if fld[BLOCK_INDEXES.LOCAL_TYPE.VAR] and fld[BLOCK_INDEXES.LOCAL_TYPE.VALUE] then
               local vname = fld[BLOCK_INDEXES.LOCAL_TYPE.VAR].tk
               local nt_node = parse_newtype(state, fld[BLOCK_INDEXES.LOCAL_TYPE.VALUE])
               if nt_node and nt_node.newtype then
                  store_field_in_record(state, fld, vname, nt_node.newtype, decl, meta, comments)
               end
            end
            for i = #pending_field_comments, 1, -1 do
               table.remove(pending_field_comments, i)
            end
         else
            for i = #pending_field_comments, 1, -1 do
               table.remove(pending_field_comments, i)
            end
         end
      end
   end

   parse_field_list(block[BLOCK_INDEXES.RECORD.FIELDS], false)
   parse_field_list(block[BLOCK_INDEXES.RECORD.META_FIELDS], true)

   if block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE] then
      local where_macroexp = parse_where_clause(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], decl)
      local typ = new_type(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], "function") as FunctionType
      typ.is_method = true
      typ.min_arity = 1
      local self_arg = a_type(where_macroexp, "self", { display_type = decl } as SelfType)
      typ.args = new_tuple(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], { self_arg })
      typ.rets = new_tuple(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], { new_type(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], "boolean") })
      typ.macroexp = where_macroexp
      store_field_in_record(state, block[BLOCK_INDEXES.RECORD.WHERE_CLAUSE], "__is", typ, decl, true)
   end

   return decl
end

parse_simple_type_or_nominal = function(state: ParseState, block: Block): FirstOrderType
   local tk = block.tk
   local st = simple_types[tk as TypeName]
   local rest = block[BLOCK_INDEXES.NOMINAL_TYPE.NAME + 1]
   local qualified = rest and (rest.kind == "identifier" or (rest.kind == "error_block" and rest.tk == "."))
   if st and not qualified then
      return new_type(state, block, tk as TypeName) as StructuralType
   elseif tk == "table" and block.kind ~= "nominal_type" then -- reader already turns plain `table` into map_type
      local typ = new_type(state, block, "map") as MapType
      typ.keys = new_type(state, block, "any")
      typ.values = new_type(state, block, "any")
      return typ
   end

   if block.kind == "nominal_type" then
      local name_block = block[BLOCK_INDEXES.NOMINAL_TYPE.NAME] or block[1]
      if name_block and name_block.kind == "nominal_type" then
         return parse_simple_type_or_nominal(state, name_block)
      end

      local typ = new_nominal(state, block)
      typ.names = {}
      local current_block_idx = 1

      if block[current_block_idx] and block[current_block_idx].kind == "identifier" then
         table.insert(typ.names, block[current_block_idx].tk)
         current_block_idx = current_block_idx + 1
      elseif block.tk and block.tk ~= "" then
         table.insert(typ.names, block.tk)
      else
         if name_block and name_block.kind == "identifier" then
            table.insert(typ.names, name_block.tk)
            if block[1] == name_block then
               current_block_idx = current_block_idx + 1
            end
         else
            fail(state, block, "Nominal type block has no initial name part in tk or first child.")
            table.insert(typ.names, "unknown_nominal_type")
            return typ
         end
      end

      -- Keep the source position of each dot for type namespace completion.
      -- For an unfinished name, the recovery block occupies the trailing dot.
      local suffix = block[current_block_idx]
      while suffix do
         local dot: Block
         if suffix.kind == "identifier" then
            dot = suffix[BLOCK_INDEXES.NOMINAL_TYPE_PART.DOT]
         elseif suffix.kind == "error_block" and suffix.tk == "." then
            dot = suffix
         end
         if dot then
            typ.qualifier_dots = typ.qualifier_dots or {}
            typ.qualifier_dots[#typ.names] = { f = dot.f, y = dot.y, x = dot.x }
         end
         if suffix.kind ~= "identifier" then break end
         table.insert(typ.names, suffix.tk)
         current_block_idx = current_block_idx + 1
         suffix = block[current_block_idx]
      end

      -- typeargs are the last child and a typelist
      if suffix and suffix.kind == "type_list" then
         typ.typevals = {}
         for _, tv_block in ipairs(suffix) do
            local parsed_tv = parse_type(state, tv_block)
            if parsed_tv then
               table.insert(typ.typevals, parsed_tv as FirstOrderType)
            else
               fail(state, tv_block, "Invalid type argument in nominal type.")
            end
         end
      elseif suffix and suffix.kind == "error_block" then
         typ.resolved = new_type(state, suffix, "invalid")
      end
      if #typ.names == 0 then -- Should ideally not be reached if logic above is sound
         fail(state, block, "Nominal type ended up with no name parts.")
         table.insert(typ.names, block.tk or "unknown_nominal_final")
      end
      return typ
   end

   return new_nominal(state, block, tk)
end

parse_base_type = function(state: ParseState, block: Block): FirstClassType
   if not block then
      fail(state, { y = 1, x = 1 }, "expected a type")
      return new_type(state, { y = 1, x = 1 }, "any") as FirstClassType
   end

   local tk = block.tk

   if block.kind == "typeof_type" then
      local t = new_type(state, block, "typeof") as types.TypeofType
      t.operand = parse_expression(state, block[BLOCK_INDEXES.TYPEOF_TYPE.EXP])
      return t
   elseif block.kind == "pack_expansion" then
      local t = new_type(state, block, "pack_expansion") as types.PackExpansionType
      t.pattern = parse_type(state, block[1])
      return t
   elseif block.kind == "identifier" or block.kind == "nominal_type" or simple_types[tk as TypeName] then
      return parse_simple_type_or_nominal(state, block)
  elseif block.kind == "function" then
      return parse_function_type(state, block)
  elseif block.kind == "generic_type" then
      local typeargs = parse_typeargs_if_any(state, block[BLOCK_INDEXES.GENERIC_TYPE.TYPEARGS])
      local base = parse_base_type(state, block[BLOCK_INDEXES.GENERIC_TYPE.BASE]) as FirstOrderType
      return new_generic(state, block, typeargs, base)
  elseif block.kind as string == "record" then
      return parse_record_like_type(state, block, "record")
  elseif block.kind == "interface" then
      return parse_record_like_type(state, block, "interface")
  elseif block.kind == "array_type" then
      local decl = new_type(state, block, "array") as ArrayType
      decl.elements = parse_type(state, block[BLOCK_INDEXES.ARRAY_TYPE.ELEMENT])
      end_at(decl as Node, block)
      return decl
  elseif block.kind == "map_type" then
      local decl = new_type(state, block, "map") as MapType
      decl.keys = parse_type(state, block[BLOCK_INDEXES.MAP_TYPE.KEYS])
      decl.values = parse_type(state, block[BLOCK_INDEXES.MAP_TYPE.VALUES])
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "type_list" and block.tk == "{" then
      local decl = new_type(state, block, "tupletable") as TupleTableType
      decl.types = {}
      for _, t in ipairs(block) do
         table.insert(decl.types, parse_type(state, t))
      end
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "union_type" then
      local u = new_type(state, block, "union") as UnionType
      u.types = {}
      for _, t in ipairs(block) do
         table.insert(u.types, parse_type(state, t))
      end
      end_at(u as Node, block)
      return u
   elseif block.kind == "string" then
      local decl = new_type(state, block, "string") as StringType
      decl.literal = string_contents(block.tk)
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "number" then
      local decl = new_type(state, block, "number") as NumberType
      decl.literal = block_number_value(block)
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "integer" then
      local decl = new_type(state, block, "integer") as IntegerType
      decl.literal = block_number_value(block)
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "boolean" then
      local decl = new_type(state, block, "boolean") as BooleanType
      decl.literal = block.tk == "true"
      end_at(decl as Node, block)
      return decl
   elseif block.kind == "nil" then
      return new_type(state, block, "nil") as NilType
   end

   fail(state, block, "expected a type")
   return new_type(state, block, "any") as FirstClassType
end

parse_type = function(state: ParseState, block: Block): Type
   if not block then
      return new_type(state, { y = 1, x = 1 }, "any")
   end

   if block.kind == "paren" then
      if not block[BLOCK_INDEXES.PAREN.EXP] then
         fail(state, block, "empty parentheses in type")
         return new_type(state, block, "any")
      end
      return parse_type(state, block[BLOCK_INDEXES.PAREN.EXP])
   end

   if block.kind == "union_type" then
      local u = new_type(state, block, "union") as UnionType
      u.types = {}
      for _, t in ipairs(block) do
         table.insert(u.types, parse_base_type(state, t))
      end
      return u
   end

   if block.kind == "type_list" and block.tk == "{" then
      return parse_base_type(state, block)
   end

   local bt: FirstClassType = parse_base_type(state, block)
   if not bt then
      fail(state, block, "failed to parse type")
      return new_type(state, block, "any")
   end

   return bt
end

parse_type_list = function(state: ParseState, block: Block, mode: ParseTypeListMode): TupleType, boolean, integer, {integer: boolean}
   local t, list = new_tuple(state, block or { y = 1, x = 1, tk = "", kind = "type_list"}) -- Ensure block is not nil for new_tuple
   local maybe_method = false
   local min_arity = 0
   local opt_args: {integer: boolean}

   -- When no tuple was provided simply return an empty tuple
   if not block then
      return t, maybe_method, min_arity, opt_args
   end

   assert(block.kind == "tuple_type")
   local type_list_block = block[1]
   assert(type_list_block.kind == "type_list")
   assert(not block[2])

   for idx, item in ipairs(type_list_block) do
      if item.kind == "argument_type" then -- Used by parse_argument_type_list
         local arg_name = item[BLOCK_INDEXES.ARGUMENT_TYPE.NAME]
         local arg_type = item[BLOCK_INDEXES.ARGUMENT_TYPE.TYPE]
         local arg_va   = item[BLOCK_INDEXES.ARGUMENT_TYPE.VARARG]
         local arg_opt  = item[BLOCK_INDEXES.ARGUMENT_TYPE.OPTIONAL]

         if arg_name and arg_name.kind == "identifier" and arg_name.tk == "self" and #list == 0 then
            maybe_method = true
         end

         local typ = parse_type(state, arg_type)
         if typ then
            table.insert(list, typ)
         else
            fail(state, item, "invalid type in list")
         end

         if arg_opt then
            opt_args = opt_args or {}
            opt_args[#list] = true
         end

         if arg_va and idx < #type_list_block then
            local msg = "'...' can only be last in a type list"
            if mode == "decltuple" then
               msg = "'...' can only be last argument"
            end
            fail(state, item, msg)
         end

         if arg_va then
            t.is_va = true
         end
         if not arg_opt and not arg_va then
            min_arity = min_arity + 1
         end
      elseif item.kind == "..." then
         if idx == #type_list_block then
            t.is_va = true
         else
            local msg = "'...' can only be last in a type list"
            if mode == "decltuple" then
               msg = "'...' can only be last argument"
            end
            fail(state, item, msg)
         end
      else
         local parsed_type = parse_type(state, item)
         if parsed_type then
            table.insert(list, parsed_type)
         else
            fail(state, item, "invalid type in list")
         end
      end
   end

   return t, maybe_method, min_arity, opt_args
end

function ast.parse_type(state: ParseState, block: Block): Type
   return parse_type(state, block)
end

function ast.parse_type_list(state: ParseState, block: Block, mode: ParseTypeListMode): TupleType, boolean, integer, {integer: boolean}
   return parse_type_list(state, block, mode)
end

function ast.operator(node: Node, arity: integer, op: string): Operator
   return { y = node.y, x = node.x, arity = arity, op = op, prec = precedences[arity][op] }
end

function ast.node_is_funcall(node: Node): boolean
   return node.kind == "op" and node.op.op == "@funcall"
end

function ast.node_is_require_call(n: Node): string
   if n.kind == "op" and n.op.op == "." then
      -- `require("str").something`
      return ast.node_is_require_call(n.e1)
   elseif n.kind == "op" and n.op.op == "@funcall"
      and n.e1.kind == "variable" and n.e1.tk == "require"
      and n.e2.kind == "expression_list" and #n.e2 == 1
      and n.e2[1].kind == "string"
   then
      -- `require("str")`
      return n.e2[1].conststr
   end
   return nil -- table.insert cares about arity
end

function ast.node_at(w: Where, n: Node): Node
   n.f = assert(w.f)
   n.x = w.x
   n.y = w.y
   return n
end

return ast
