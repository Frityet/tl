--#pragma strict_nil off
local record targets
   enum GenTarget
      "luajit"
      "5.1"
      "5.3"
      "5.4"
      "5.5"
   end
end

function targets.detect(override?: string): targets.GenTarget
   local version = override or _VERSION
   if version == "Lua 5.1"
      or version == "Lua 5.2" then
      return "5.1"
   elseif version == "Lua 5.3" then
      return "5.3"
   elseif version == "Lua 5.4" then
      return "5.4"
   elseif version == "Lua 5.5" then
      return "5.5"
   end
end

-- Read integer suffixes in two 32-bit words. The compiler may itself run on
-- a double-only VM, even when generating exact 64-bit integers for Lua 5.3+.
local function integer_literal(text: string, unsigned: boolean, target: targets.GenTarget): string, string
   local base, start = 10, 1
   local prefix = text:sub(1, 2):lower()
   if prefix == "0x" then base, start = 16, 3
   elseif prefix == "0b" then base, start = 2, 3 end
   local word = 4294967296
   local hi, lo = 0, 0
   for i = start, #text do
      local digit = tonumber(text:sub(i, i), base)
      if not digit then return nil, "malformed 64-bit integer literal" end
      lo = lo * base + digit
      hi = hi * base + math.floor(lo / word)
      if hi >= word then return nil, "integer literal exceeds 64 bits" end
      lo = lo % word
   end

   local negative = not unsigned and hi >= word / 2
   if target ~= "5.1" then
      if unsigned and hi >= word / 2 then
         return nil, "unsigned literal exceeds the target's signed integer range"
      end
      return ("0x" .. string.format("%08x%08x", hi, lo):gsub("^0+(%x)", "%1"))
   end
   if negative then
      hi, lo = word - hi - (lo == 0 and 0 or 1), (-lo) % word
   end
   -- A double has 53 significant bits. Verify the discarded low bits before
   -- converting so that an inexact host number never passes a round-trip check.
   local significant = hi
   local divisor = 1
   while significant >= 2097152 do
      significant = math.floor(significant / 2)
      divisor = divisor * 2
   end
   if lo % divisor ~= 0 then return nil, "integer literal cannot be represented exactly on Lua 5.1" end
   local magnitude = string.format("%.0f", hi * 4294967296.0 + lo)
   return negative and "(-" .. magnitude .. ")" or magnitude
end

function targets.number_literal(text: string, target: targets.GenTarget): string, string
   text = text:gsub("_", "")
   if target == "luajit" then return text end
   if text:match("[iI]$") then
      return nil, "imaginary literals require the luajit target"
   end
   local digits, suffix = text:match("^(.-)([uU]?[lL][lL])$")
   if suffix then
      return integer_literal(digits, #suffix == 3, target)
   end
   if text:match("^0[bB]") then
      local bits = text:sub(3):gsub("^0+", "")
      if bits == "" then return "0" end
      local padded = ("0"):rep((-#bits) % 4) .. bits
      local hex = padded:gsub("....", function(nibble: string): string
         return string.format("%x", tonumber(nibble, 2))
      end)
      -- A high-bit hex integer wraps on integer VMs. Use a hex float when the
      -- original positive binary numeral is outside their signed range.
      text = "0x" .. hex .. (#bits >= 64 and "p0" or "")
   end
   if target == "5.1" and text:match("^0[xX]") and text:find("[.pP]") then
      local n = tonumber(text)
      if n == math.huge then return "1e999" end
      return (string.format("%.17g", n))
   end
   return text
end

return targets
