local util = require("spec.util")

describe("subtyping of self", function()
   it("self type resolves from abstract interface to concrete records, implicit self type by name (#756)", util.check([[
      local interface SoundMaker
         make_sound: function(self)
      end

      local record Animal is SoundMaker
         species: string
      end

      function Animal:create(species: string): Animal
         return setmetatable({ species = species }, { __index = Animal })
      end

      function Animal:make_sound()
         print("Animal sound")
      end

      local record Person is SoundMaker
         name: string
      end

      function Person:create(name: string): Person
         return setmetatable({ name = name }, { __index = Person })
      end

      function Person:make_sound()
         print("Person sound")
      end

      local things: {SoundMaker} = {
         Animal:create("Dog"),
         Person:create("John")
      }

      for _, thing in ipairs(things) do
         thing:make_sound()
      end
   ]]))

   it("self type resolves from abstract interface to concrete records, explicit use of self type (#756)", util.check([[
      local interface SoundMaker
         make_sound: function(self: self)
      end

      local record Animal is SoundMaker
         species: string
      end

      function Animal:create(species: string): Animal
         return setmetatable({ species = species }, { __index = Animal })
      end

      function Animal:make_sound()
         print("Animal sound")
      end

      local record Person is SoundMaker
         name: string
      end

      function Person:create(name: string): Person
         return setmetatable({ name = name }, { __index = Person })
      end

      function Person:make_sound()
         print("Person sound")
      end

      local things: {SoundMaker} = {
         Animal:create("Dog"),
         Person:create("John")
      }

      for _, thing in ipairs(things) do
         thing:make_sound()
      end
   ]]))

   it("self type resolves from abstract interface to concrete records, self type self-reference heuristic (#756)", util.check([[
      local interface SoundMaker
         make_sound: function(self: SoundMaker)
      end

      local record Animal is SoundMaker
         species: string
      end

      function Animal:create(species: string): Animal
         return setmetatable({ species = species }, { __index = Animal })
      end

      function Animal:make_sound()
         print("Animal sound")
      end

      local record Person is SoundMaker
         name: string
      end

      function Person:create(name: string): Person
         return setmetatable({ name = name }, { __index = Person })
      end

      function Person:make_sound()
         print("Person sound")
      end

      local things: {SoundMaker} = {
         Animal:create("Dog"),
         Person:create("John")
      }

      for _, thing in ipairs(things) do
         thing:make_sound()
      end
   ]]))

   it("preserves the instantiated interface in self results", util.check([[
      local interface Box<T>
         copy: function(self): self
         get: function(self): T
         metamethod __call: function(self): self
      end

      local function copy(b: Box<integer>): Box<integer>
         local other = b:copy()
         local n: integer = other:get()
         print(n)
         return other()
      end

      local function nullable(b: Box<integer> | nil): Box<integer>
         return b:copy()
      end

      local function clone<S is Box<integer>>(b: S): S
         return b:copy()
      end
   ]]))

   it("binds self before chaining generic and overloaded interface methods", util.check([[
      local interface Box<T>
         tag: function<U>(self, U): self
         update: function(self): self
         update: function(self, T): self
         get: function(self): T
      end

      local function read(b: Box<integer>): integer
         local tagged = b:tag("label")
         local updated = tagged:update(1)
         return updated:get()
      end
   ]]))

   it("uses the derived interface and its whole type pack for inherited self", util.check([[
      local interface Filterable<T, ...Rest>
         filter: function(self, function(T, Rest...): boolean): self
      end
      local interface Stream<T, ...Rest> is Filterable<T, Rest...>
         first: function(self): (T, Rest...)
      end

      local function select_pair(s: Stream<integer, string>): (integer, string)
         local kept: Stream<integer, string> = s:filter(|i, v| -> i == #v)
         return kept:first()
      end
   ]]))

   it("rejects changing the type argument of an interface self result", util.check_type_error([[
      local interface Box<T>
         copy: function(self): self
         get: function(self): T
      end
      local function wrong(b: Box<integer>): Box<string>
         return b:copy()
      end
   ]], {
      { y = 6, msg = "in return value: types are incompatible" },
   }))

   it("a self variable that is not a self-referential type has no special behavior", util.check_type_error([[
      local interface SoundMaker
         make_sound: function(self: integer)
      end

      local record Animal is SoundMaker
         species: string
      end

      function Animal:create(species: string): Animal
         return setmetatable({ species = species }, { __index = Animal })
      end

      function Animal:make_sound()
         print("Animal sound")
      end

      local record Person is SoundMaker
         name: string
      end

      function Person:create(name: string): Person
         return setmetatable({ name = name }, { __index = Person })
      end

      function Person:make_sound()
         print("Person sound")
      end

      local things: {SoundMaker} = {
         Animal:create("Dog"),
         Person:create("John")
      }

      for _, thing in ipairs(things) do
         thing:make_sound()
      end
   ]], {
      { y = 13, msg = "type signature of 'make_sound' does not match its declaration in Animal: argument 0: got Animal, expected integer" },
      { y = 25, msg = "type signature of 'make_sound' does not match its declaration in Person: argument 0: got Person, expected integer" },
      { y = 35, msg = "self: got SoundMaker, expected integer" },
   }))

end)

