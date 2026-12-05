local tl = require('teal.api.v2')

describe('auxlib struct macro', function()
   local imports = [[local structs = require('auxlib.struct')
local macro (struct)! = structs.(struct)!
]]
   local function compile(source)
      local ast, errors = tl.parse(imports .. source, 'struct-fixture.tl')
      assert.same({}, errors)
      return tl.check(ast, 'struct-fixture.tl', {gen_target = '5.1', gen_compat = 'off', feat_strict_nil = 'on'})
   end
   local function run(source)
      local checked = compile(source)
      assert.same({}, checked.type_errors)
      local output, err = tl.generate(checked.ast, '5.1')
      assert.is_nil(err)
      return assert(loadstring(output), output)()
   end
   local function rejects(source, message)
      local _, errors = tl.parse(imports .. source, 'struct-fixture.tl')
      assert.is_true(#errors > 0)
      assert.matches(message, errors[1].msg, 1, true)
   end
   local function type_error(source, message)
      local checked = compile(source)
      assert.is_true(#checked.type_errors > 0)
      for _, err in ipairs(checked.type_errors) do
         if err.msg:find(message, 1, true) then return end
      end
      error('missing type error: ' .. message)
   end

   it('uses instance-first hooks and a raw setter write', function()
      assert.same({1, 'bob', 30}, {run([[
         struct Sample {
            constructor(auto);
            id: integer = property {required, invariant = x -> x._id > 0};
            name: string = property {required, set = |self, new| -> do self._name = new:lower() end};
            score: number = property {default = 2, get = x -> x._score * 10};
         }
         local value = Sample:create(1, "ADA")
         value.name = "BOB"
         value.score = 3
         return value.id, value.name, value.score
      ]])})
   end)

   it('keeps public keys absent so every write invokes the setter', function()
      local value = run([[
         struct Sample {
            constructor(auto);
            value: integer = property {default = 0, set = |self, new| -> do self._value = self._value + new end};
         }
         return Sample:create()
      ]])
      value.value = 2
      value.value = 3
      assert.equals(5, value.value)
      assert.equals(5, rawget(value, '_value'))
      assert.is_nil(rawget(value, 'value'))
   end)

   it('preserves false and nil getter results', function()
      assert.same({false, nil}, {run([[
         struct Sample {
            constructor(auto);
            enabled: boolean = property {default = true, get = x -> not x._enabled};
            optional: string | nil = property {default = "stored", get = x -> nil};
         }
         local value = Sample:create()
         return value.enabled, value.optional
      ]])})
   end)

   it('supports nullable properties with strict nil enabled', function()
      assert.equals(0, run([[
         struct Sample {
            value: string | nil = property {default = "hello", get = x -> x._value};
            tags: {string} = {};
         }
         local value = Sample:from {}
         value.value = nil
         assert(value.value == nil)
         return #value.tags
      ]]))
   end)

   it('preserves names captured by defaults and setters', function()
      assert.equals(8, run([[
         local __struct_module = 5
         local __struct_current = 3
         struct Sample {
            constructor(auto);
            value: integer = property {
               default = __struct_module;
               set = |self, new| -> do self._value = new + __struct_current end;
            };
         }
         return Sample:create().value
      ]]))
   end)

   it('leaves a field unchanged when validation fails', function()
      local value = run([[
         struct Sample {
            constructor(auto);
            value: integer = property {required, invariant = x -> x._value > 0, message = "must be positive"};
         }
         return Sample:create(3)
      ]])
      assert.has_error(function() value.value = 0 end, 'Sample.value: must be positive')
      assert.equals(3, value.value)
   end)

   it('validates after setter normalization', function()
      assert.equals(4, run([[
         struct Sample {
            constructor(auto);
            value: integer = property {required,
               set = |self, new| -> do self._value = math.abs(new) end;
               invariant = x -> x._value > 0;
            };
         }
         return Sample:create(-4).value
      ]]))
   end)

   it('runs each field invariant once per construction and assignment', function()
      assert.equals(2, run([[
         local checks = 0
         struct Sample {
            constructor(auto);
            value: integer = property {required,
               invariant = x -> do checks = checks + 1; return x._value > 0 end;
            };
         }
         local value = Sample:create(1)
         value.value = 2
         return checks
      ]]))
   end)

   it('evaluates defaults for each instance, only when omitted', function()
      assert.same({1, 2, 2, 0, 7}, {run([[
         local calls = 0
         local function next_value(): integer calls = calls + 1; return calls end
         struct Sample {
            constructor(auto);
            serial: integer = next_value();
            tags: {integer} = {};
         }
         local a, b, c = Sample:create(), Sample:create(nil), Sample:create(7)
         a.tags[1] = 9
         return a.serial, b.serial, calls, #b.tags, c.serial
      ]])})
   end)

   it('supports named construction and ordinary record methods', function()
      assert.equals(5, run([[
         struct Sample { id: integer = property {required}; extra: integer = 2; }
         function Sample:sum(): integer return self.id + self.extra end
         local value = Sample:from {id = 3}
         return value:sum()
      ]]))
   end)

   it('allows a handwritten create without a constructor mode', function()
      assert.equals(42, run([[
         struct Sample { id: integer = property {required}; }
         function Sample:create(id: integer): Sample return self:from {id = id} end
         return Sample:create(42).id
      ]]))
   end)

   it('rejects missing required and unknown constructor fields at runtime', function()
      local Sample = run('struct Sample {constructor(auto); id: integer = property {required};}\nreturn Sample')
      assert.has_error(function() Sample:create() end, 'Sample.id: a value is required')
      assert.has_error(function() Sample:from {id = 1, missing = 2} end, "Sample: unknown constructor field 'missing'")
      assert.has_error(function() Sample:create(1, 2) end, 'Sample: too many constructor arguments')
   end)

   it('supports whole-record invariants and rejects invalid writes before committing', function()
      local value = run([[
         struct Range {
            constructor(auto), invariant (x -> x.low <= x.high);
            low: integer = 1; high: integer = 5;
         }
         return Range:create()
      ]])
      assert.has_error(function() value.low = 6 end, 'Range: struct invariant failed')
      assert.equals(1, value.low)
      value.low = 4
      assert.equals(4, value.low)
      assert.equals(value, value:validate())
   end)

   it('supports readonly properties after construction', function()
      local value = run([[
         struct Sample {
            constructor(auto);
            id: integer = property {required, readonly = true};
         }
         return Sample:create(7)
      ]])
      assert.equals(7, value.id)
      assert.has_error(function() value.id = 8 end, 'Sample.id: property is readonly')
      assert.equals(7, value.id)
   end)

   it('rejects unknown property writes', function()
      local value = run('struct Sample {constructor(auto); value: integer = 0;}\nreturn Sample:create()')
      assert.has_error(function() value.unknown = 1 end, "Sample: unknown property 'unknown'")
   end)

   it('supports handwritten methods through native interfaces', function()
      assert.equals('item:7', run([[
         local interface Labelled
            id: integer
            label: function(self: Labelled): string
         end
         struct Sample {
            implements(Labelled), constructor(auto);
            id: integer = property {required};
         }
         function Sample:label(): string return "item:" .. tostring(self.id) end
         local value: Labelled = Sample:create(7)
         return value:label()
      ]]))
   end)

   it('type-checks interface field conformance', function()
      type_error([[
         local interface HasId id: integer end
         struct Sample {implements(HasId); id: string = property {required};}
      ]], 'does not match definition in interface')
   end)

   it('type-checks getter, invariant and setter contracts', function()
      type_error('struct Sample {value: integer = property {default = 0, get = x -> "bad"};}', 'integer')
      type_error('struct Sample {value: integer = property {required, invariant = x -> x._value + 1};}', 'boolean')
      type_error('struct Sample {value: string = property {required, set = |self, new| -> do self._value = 4 end};}', 'string')
   end)

   it('type-checks constructor calls, public writes and named inputs', function()
      type_error('struct Sample {constructor(auto); id: integer = property {required};}\nlocal x = Sample:create("bad")', 'integer')
      type_error('struct Sample {constructor(auto); id: integer = property {required};}\nlocal x = Sample:create(1); x.id = "bad"', 'integer')
      type_error('struct Sample {id: integer = property {required};}\nlocal x = Sample:from {}', 'missing')
   end)

   it('exposes typed raw backing fields including nil slots', function()
      local value = run([[
         struct Sample {
            id: integer = property {required, readonly = true, invariant = x -> x._id > 0};
            tag: string | nil = property {default = nil, get = x -> x._tag or "empty"};
         }
         local x = Sample:from {id = 3}
         x._id = -1
         x._tag = "first"
         assert(x.tag == "first")
         x._tag = nil
         assert(x._tag == nil and x.tag == "empty")
         return x
      ]])
      assert.has_error(function() value:validate() end, 'Sample.id: invariant failed')
      type_error('struct Sample {id: integer = 0;} local x = Sample:from {} x._id = "bad"', 'integer')
   end)

   it('computes a read-only property from sibling fields and omits it from constructors', function()
      local Sample = run([[
         struct Sample {
            constructor(auto);
            remaining: integer = property {get = self -> self.finish - self.offset};
            finish: integer = property {required, invariant = self -> self.remaining >= 0};
            offset: integer = 1;
         }
         return Sample
      ]])
      local x = Sample:create(6)
      assert.equals(5, x.remaining)
      assert.is_nil(rawget(x, '_remaining'))
      assert.has_error(function() x.offset = 7 end, 'Sample.finish: invariant failed')
      assert.equals(1, x.offset)
      x.offset = 2
      assert.equals(4, x.remaining)
      assert.has_error(function() x.remaining = 1 end, 'Sample.remaining: property is readonly')
      assert.has_error(function() Sample:from {finish = 6, remaining = 1} end, "Sample: unknown constructor field 'remaining'")
      assert.has_error(function() Sample:create(6, 1, 1) end, 'Sample: too many constructor arguments')
      type_error('struct Sample {v: integer = property {get = self -> 1};} local x = Sample:from {v = 1}', 'v')
   end)

   it('rolls back all raw writes when a setter throws', function()
      local x = run([[
         struct Sample {
            value: integer = property {default = 1, set = |self, n| -> do
               self._value = n
               if n == 0 then self._other = "changed"; error("zero", 0) end
            end};
            other: string | nil = nil;
         }
         return Sample:from {}
      ]])
      assert.has_error(function() x.value = 0 end, 'zero')
      assert.equals(1, x._value)
      assert.is_nil(x._other)
   end)

   it('rejects the removed deriving header', function()
      rejects('struct Sample {deriving {Equal}; value: integer = 0;}', "unknown header 'deriving'")
   end)

   it('diagnoses malformed metadata and naming conflicts', function()
      rejects('struct Sample(T) {value: T = property {required};}', 'generic parameters are deferred')
      rejects('struct Sample {constructor(manual); value: integer = 0;}', 'constructor only accepts auto')
      rejects('struct Sample {value: integer = 0; _value: integer = 1;}', 'backing field collision')
      rejects('struct Sample {value: integer = 0; value: integer = 1;}', 'duplicate field')
      rejects('struct Sample {value: integer = required;}', 'use property { required }')
      rejects('struct Sample {value: integer = property {required, default = 1};}', 'required and default')
      rejects('struct Sample {value: integer = property {required, required};}', 'duplicate metadata')
      rejects('struct Sample {value: integer = property {required, set = n -> n};}', 'set expects self and the new value')
      rejects('struct Sample {value: integer = property {get = || -> 1};}', 'get expects self')
      rejects('struct Sample {value: integer = property {get = x -> 1, readonly = false};}', 'computed property is read-only')
      rejects('struct Sample {value: integer = property {required, typo = true};}', 'unknown property option')
   end)
end)
