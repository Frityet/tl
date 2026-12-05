local tl = require('teal.api.v2')
local util = require('spec.util')

local imports = [[
local bindings = require("auxlib.ffi")
local macro ffi! = bindings.ffi!
]]

local function compile(source, gen_target)
   local ast, syntax_errors = tl.parse(imports .. source, 'ffi-fixture.tl')
   assert.same({}, syntax_errors)
   return tl.check(ast, 'ffi-fixture.tl', {
      gen_target = gen_target or '5.1', gen_compat = 'off', feat_strict_nil = 'on',
   })
end

describe('auxlib ffi', function()
   it('orders nested struct definitions and checks the generated types', function()
      local result = compile([[
         ffi!(
            local record Lib is CLib where (lib == "first" or lib == "second")
               record Outer is CStruct
                  inner: Inner
                  next: ptr<Outer>
               end
               record Inner is CStruct
                  value: int
               end
               make: function(ptr<void>): Outer
               release: function(ptr<Outer>): void
            end
         )
         local result: Lib.Outer = Lib.make(nil)
         local value: integer = result.inner.value
         Lib.release(result.next)
         return value
      ]])
      assert.same({}, result.type_errors)
      local output = assert(tl.generate(result.ast, '5.1'))
      assert.is_true(assert(output:find('struct $Inner {', 1, true)) < assert(output:find('struct $Outer {', 1, true)))
      assert.matches('struct $Outer $make(void *)', output, 1, true)
      assert.matches('void $release(struct $Outer *)', output, 1, true)
   end)

   it('rejects arguments that do not match the C signature', function()
      local result = compile([[
         ffi!(
            local record Lib is CLib where lib == "mock"
               twice: function(int): int
            end
         )
         Lib.twice("wrong")
      ]])
      assert.equals(1, #result.type_errors)
      assert.matches('expected integer', result.type_errors[1].msg, 1, true)
   end)

   for _, case in ipairs({
      {'where lib == 42', 'twice: function(int): int', 'with or between fallback names'},
      {'where lib == "mock"', 'twice: function(unknown): int', 'unknown C type unknown'},
      {'where lib == "mock"', 'record Bad is CStruct\n member: Bad\n end', 'cyclic by-value struct dependency'},
   }) do
      it('rejects ' .. case[3], function()
         local fixture = 'ffi!(local record Lib is CLib ' .. case[1] .. '\n' .. case[2] .. '\nend)'
         local _, errors = tl.parse(imports .. fixture, 'ffi-fixture.tl')
         assert.equals(1, #errors)
         assert.matches(case[3], errors[1].msg, 1, true)
      end)
   end

   it('loads native libraries, marshals a struct, and isolates distinct symbol signatures', function()
      if not jit or jit.os ~= 'Linux' or jit.arch ~= 'x64' then
         pending('requires Linux x64 LuaJIT for by-value structs')
         return
      end
      local cc = os.execute('cc --version >/dev/null 2>&1')
      if cc ~= 0 and cc ~= true then pending('C compiler unavailable'); return end
      local dir = util.write_tmp_dir(finally, {
         ['a.c'] = [[
            struct layout { int a; const char *str; };
            struct layout tl_ffi_example(int a) {
               struct layout out = {a, "works"};
               return out;
            }
            int tl_ffi_count(const char *s) {
               int n = 0;
               while (s[n]) ++n;
               return n;
            }
            int tl_ffi_value = 3;
         ]],
         ['b.c'] = 'double tl_ffi_count(double x) { return x + 0.5; }',
      })
      for _, name in ipairs({'a', 'b'}) do
         os.execute(('cc -shared -fPIC -o %q %q'):format(dir .. name .. '.so', dir .. name .. '.c'))
         assert(io.open(dir .. name .. '.so', 'rb')):close()
      end
      local result = compile(([[
         ffi!(
            local record Lib is CLib where lib == "missing_tl_ffi_fixture" or lib == %q
               record SomeStruct is CStruct
                  a: int
                  str: ptr<const<char>>
               end
               tl_ffi_example: function(int): SomeStruct
               tl_ffi_count: function(CString): int
               tl_ffi_value: int
            end
         )
         ffi!(
            local record Other is CLib where lib == %q
               tl_ffi_count: function(double): double
            end
         )
         local result: Lib.SomeStruct = Lib.tl_ffi_example(42)
         Lib.tl_ffi_value = 7
         return result.a, bindings.string(result.str), Lib.tl_ffi_count("abc"),
            Lib.tl_ffi_value, Other.tl_ffi_count(2.25)
      ]]):format(dir .. 'a.so', dir .. 'b.so'))
      assert.same({}, result.type_errors)
      local output = assert(tl.generate(result.ast, '5.1'))
      local run = assert(loadstring(output))
      for _ = 1, 2 do
         assert.same({42, 'works', 3, 7, 2.75}, {run()})
      end
   end)
end)

describe('auxlib ffi cstruct', function()
   local function run(source, gen_target)
      gen_target = gen_target or '5.1'
      local result = compile('local ffi = require("auxlib.ffi")\nlocal native = require("ffi")\n' .. source, gen_target)
      assert.same({}, result.type_errors)
      local code = assert(tl.generate(result.ast, gen_target))
      return assert(loadstring(code))()
   end

   it('allocates flexible storage inside __new and creates a borrowed const slice', function()
      run([[
         local record Slice<ffi.cstruct!>
            length: size_t
            buffer: ffi.ptr<const<uint8_t>>
         end
         local record Buffer<ffi.cstruct!>
            length: size_t
            data: ffi.FlexibleArrayMember<uint8_t>
            metamethod __new: function(ffi.CType, {integer}): self
         end
         function Buffer:__new(ty: ffi.CType, bytes: {integer}): self
            return ffi.new(ty, #bytes, {length = #bytes, data = bytes})
         end
         function Buffer:to_slice(): Slice
            return Slice(self.length, self.data)
         end
         function Slice:first(): integer
            return self.buffer[0]
         end
         local buffer = Buffer {10, 20, 30, 40}
         local slice = buffer:to_slice()
         assert(native.istype(Buffer.ctype, buffer) and native.istype(Slice.ctype, slice))
         assert(ffi.sizeof(buffer) == assert(native.offsetof(Buffer.ctype, "data")) + 4)
         assert(slice:first() == 10 and slice.buffer[2] == 30)
         buffer.data[0] = 42
         assert(slice:first() == 42)
         assert(not pcall(function() slice.buffer[0] = 0 end))
      ]])
   end)

   it('accepts the native positional and named forms of a fixed-layout constructor', function()
      run([[
         local record Slice<ffi.cstruct!>
            length: size_t
            data: ptr<uint8_t>
         end
         local bytes = ffi.new("uint8_t[?]", 4)
         local slice = Slice(4, bytes)
         local named = Slice {length = 4, data = bytes}
         slice.data[0] = 42
         assert(native.istype(Slice.ctype, slice))
         assert(tonumber(slice.length) == 4 and named.data[0] == 42)
         assert(tonumber(Slice().length) == 0)
      ]])
   end)

   it('compares wide C fields directly with Lua integers and each other', function()
      run([[
         local record Lengths<ffi.cstruct!>
            size: size_t
            larger: uint64_t
         end
         local lengths = Lengths(4, 9007199254740993ULL)
         assert(3 < lengths.size and lengths.size > 3)
         assert(4 <= lengths.size and lengths.size >= 4)
         assert(lengths.size < lengths.larger)
         assert(9007199254740992 < lengths.larger)
         assert(not (4 < lengths.size))
      ]], "luajit")
   end)

   it('leaves a flexible array without __new to native LuaJIT', function()
      run([[
         local record Buffer<ffi.cstruct!>
            length: size_t
            data: FlexibleArrayMember<uint8_t>
         end
         local direct = Buffer.ctype(4, {length = 2}) as Buffer
         local forwarded = Buffer(4, {length = 2})
         assert(ffi.sizeof(forwarded) == ffi.sizeof(direct))
         assert(tonumber(forwarded.length) == 2)
      ]])
   end)

   it('passes the native type to __new and lets ffi.new bypass it', function()
      run([[
         local calls = 0
         local record Packet<ffi.cstruct!>
            length: size_t
            data: ffi.FlexibleArrayMember<uint8_t>
            metamethod __new: function(ffi.CType, integer, integer, ...: integer): self
            metamethod __len: function(self): integer
         end
         function Packet:__new(ty: ffi.CType, capacity: integer, length: integer, ...: integer): self
            assert(ty == self.ctype)
            assert(length <= capacity)
            calls = calls + 1
            return ffi.new(ty, capacity, {length = length, data = {...}})
         end
         function Packet:__len(): integer
            return assert(tonumber(self.length)) as integer
         end
         local packet = Packet(12, 3, 42)
         local raw: Packet = ffi.new(Packet.ctype, 12, {length = 7})
         local value: Packet | string = packet
         assert(value is Packet)
         assert(#packet == 3 and packet.data[0] == 42)
         assert(#raw == 7 and calls == 1)
         assert(native.typeof(raw) == Packet.ctype)
         local direct = Packet.ctype(12, 4) as Packet
         assert(#direct == 4 and calls == 2)
      ]])
   end)

   it('assigns independent native metatypes to records with identical layouts', function()
      run([[
         local record A<ffi.cstruct!>
            value: int
         end
         local record B<ffi.cstruct!>
            value: int
            metamethod __new: function(ffi.CType, integer): self
         end
         function B:__new(ty: ffi.CType, value: integer): self
            return ffi.new(ty, {value = value * 2})
         end
         local a, b = A {value = 3}, B(3)
         assert(a.value == 3 and b.value == 6)
         assert(native.typeof(a) ~= native.typeof(b))
         assert(not native.istype(B.ctype, a))
      ]])
   end)

   it('keeps constructor arguments typed', function()
      local result = compile([[
         local record Packet<bindings.cstruct!>
            size: size_t
            metamethod __new: function(bindings.CType, integer): self
         end
         local wrong = Packet("bad")
      ]])
      assert.equals(1, #result.type_errors)
      assert.matches('expected integer', result.type_errors[1].msg, 1, true)
   end)

   for _, fixture in ipairs({
      {'local record A<bindings.cstruct!><T> v: T end', 'expected a non-generic record'},
      {'local record A<bindings.cstruct!> tail: bindings.FlexibleArrayMember<uint8_t> length: int end', 'flexible array must be the last field'},
      {'local record A metamethod __new: function(integer): self end', 'not a valid metamethod: __new'},
      {'local record A<bindings.cstruct!> v: int metamethod __bogus: function(self): boolean end', 'not a valid metamethod: __bogus'},
   }) do
      it('rejects ' .. fixture[2], function()
         local _, errors = tl.parse(imports .. fixture[1], 'ffi-fixture.tl')
         assert.equals(1, #errors)
         assert.matches(fixture[2], errors[1].msg, 1, true)
      end)
   end
end)
