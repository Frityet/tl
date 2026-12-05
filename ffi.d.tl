local record ffi
   interface CData end
   interface Array<T> is {T}, CData
      metamethod __add: function(self, integer): self
   end
   interface CType is CData
      metamethod __call: function(CType, ...: any): any
   end
   interface CInteger is CData
      metamethod __lt: function(self, self): boolean
      metamethod __lt: function(self, integer): boolean
      metamethod __lt: function(integer, self): boolean

      metamethod __le: function(self, self): boolean
      metamethod __le: function(self, integer): boolean
      metamethod __le: function(integer, self): boolean

      metamethod __add: function(self, self): self
      metamethod __add: function(self, integer): self
      metamethod __add: function(integer, self): self
   end

   type TypeSpec = string | CData
   type CNamespace = {string:any}
   load: function(string, ? boolean): CNamespace
   string: function(any, ? integer): string
   cdef: function(string)
   new: function<T is CData>(TypeSpec, ...: any): T
   typeof: function(TypeSpec, ...: any): CType
   cast: function(TypeSpec, any): any
   metatype: function(TypeSpec, {string:any}): CType
   copy: function(any, any, ? integer)
   fill: function(any, integer, ? integer)
   gc: function<T is ffi.CData>(T, function(T) | CData | nil): T
   sizeof: function(TypeSpec, ? integer): integer | nil
   alignof: function(TypeSpec): integer
   offsetof: function(TypeSpec, string): integer | nil, integer | nil, integer | nil
   abi: function(string): boolean
   istype: function(any, any): boolean
   C: CNamespace
   os: string
end

return ffi
