// DESCRIPTION: Inherited typedefs as qualifiers for static members and types
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

class Wrapper #(type T = byte);
  typedef T value_t;

  static function int width();
    return $bits(T);
  endfunction
endclass

class Base #(type T = byte);
  typedef Wrapper#(T) public_t;
  protected typedef Wrapper#(T) protected_t;
  local typedef Wrapper#(T) private_t;

  static function int privateWidth();
    return Base#(T)::private_t::width();
  endfunction
endclass

typedef class Leaf;

class User;
  Leaf::public_t::value_t value;

  static function int f();
    return Leaf::public_t::width();
  endfunction
endclass

virtual class Mid extends Base#(shortint);
endclass

class Leaf extends Mid;
  static function bit protectedWidthsMatch();
    return Leaf::protected_t::width() == 16 && Base#(shortint)::protected_t::width() == 16;
  endfunction
endclass

typedef Wrapper#(byte) public_t;
typedef Wrapper#(byte) global_t;

class Wide extends Base#(longint);
  public_t::value_t value;
  protected_t::value_t protected_value;
endclass

class Wide2 extends Base#(longint);
  class Inner;
    public_t::value_t value;
    protected_t::value_t protected_value;
    global_t::value_t global_value;
  endclass
  class InnerShadow;
    typedef Wrapper#(shortint) public_t;
    public_t::value_t value;
  endclass
endclass

class Shadow extends Mid;
  typedef Wrapper#(int) public_t;
endclass

interface class IPlain;
  typedef shortint value_t;
endclass

interface class ILeft extends IPlain;
endclass

interface class IRight extends IPlain;
endclass

interface class IDiamond extends ILeft, IRight;
endclass

class Impl implements IDiamond;
  protected typedef IDiamond protected_t;
  local typedef IDiamond private_t;
  Impl::private_t::value_t private_value;
endclass

class DerivedImpl extends Impl;
  Impl::protected_t::value_t protected_value;
endclass

interface class IBase #(type T = byte);
  typedef Wrapper#(T) public_t;
endclass

// Parameterized base listed after another base
interface class ISecond extends IPlain, IBase#(int);
endclass

// Parameterized base reached through a non-parameterized later base
interface class IMid extends IBase#(shortint);
endclass

interface class IDeep extends IPlain, IMid;
endclass

// Typedefs inherited through 'extends' qualify names in an interface class
interface class IUse extends IBase#(shortint);
  typedef public_t::value_t value_t;
endclass

// Typedefs inherited through a non-parameterized base qualify names
class MidUser extends Mid;
  public_t::value_t value;
endclass

package hidden_pkg;
  class Bag #(int N = 1);
    logic [N-1:0] v;
  endclass
endpackage

interface class IHide #(int N = 1);
  typedef Wrapper#(int) hidden_pkg;
endclass

interface class IHideExt #(int N = 1) extends IHide#(N);
endclass

// Typedefs are not inherited through 'implements', so the package is named
class ImplHide implements IHide#(2);
  hidden_pkg::Bag#(7) bag;
endclass

class ImplHideExt implements IHideExt#(3);
  hidden_pkg::Bag#(5) bag;
endclass

class ImplHideSub extends ImplHide;
  hidden_pkg::Bag#(9) other;
endclass

package spec_pkg;
  typedef struct packed {
    int unsigned width;
    int unsigned depth;
  } cfg_t;
  localparam cfg_t DEFAULT_CFG = '{width: 7, depth: 3};
  localparam cfg_t WIDE_CFG = '{width: 15, depth: 1};
  localparam cfg_t WIDER_CFG = '{width: 31, depth: 2};
  class Item #(
      cfg_t CFG = DEFAULT_CFG
  );
    localparam int W = CFG.width;
    typedef logic [CFG.width-1:0] data_t;
    logic [CFG.width-1:0] data;
    static function int width();
      return CFG.width;
    endfunction
  endclass
  typedef logic [14:0] value_t;
  interface class Ifc #(
      int N = 1
  );
  endclass
endpackage

class SpecRoot;
endclass

// A base given by a type parameter
virtual class SpecMixin #(
    type BASE = SpecRoot
) extends BASE;
endclass

class SpecDefaultUser;
  spec_pkg::Item item;
endclass

// Specializations of a package class qualified by its package
class SpecMixinUser extends SpecMixin;
  typedef spec_pkg::Item#(spec_pkg::DEFAULT_CFG) item_t;
  item_t item;
  spec_pkg::Item #(spec_pkg::WIDE_CFG) wide_item;
endclass

class SpecParamUser extends Base #(int);
  spec_pkg::Item #(spec_pkg::WIDER_CFG) item;
endclass

// An inherited typedef hides the package of the same name
class SpecShadowBase #(
    type T = int
);
  typedef Wrapper#(shortint) spec_pkg;
endclass

class SpecShadowUser extends SpecShadowBase #(int);
  spec_pkg::value_t value;
endclass

class SpecLocalBase #(
    type T = int
);
  local int spec_pkg;
endclass

// A local member of a base class does not hide the package
class SpecLocalUser extends SpecLocalBase #(int);
  spec_pkg::Item #(spec_pkg::WIDE_CFG) item;
endclass

class SpecLocalTypeBase #(
    type T = int
);
  local typedef Wrapper#(int) spec_pkg;
endclass

class SpecLocalTypeUser extends SpecLocalTypeBase #(int);
  spec_pkg::Item #(spec_pkg::WIDE_CFG) item;
endclass

class SpecLocalFuncBase #(
    type T = int
);
  local function void spec_pkg();
  endfunction
endclass

class SpecLocalFuncUser extends SpecLocalFuncBase #(int);
  spec_pkg::Item #(spec_pkg::WIDE_CFG) item;
endclass

interface class SpecHideIface #(
    int N = 1
);
  typedef Wrapper#(int) spec_pkg;
endclass

// Typedefs are not inherited through 'implements', so the package is named
class SpecImplUser extends Base #(int) implements SpecHideIface#(2);
  spec_pkg::Item #(spec_pkg::WIDE_CFG) item;
endclass

class SpecImplLocalUser extends SpecLocalBase #(int) implements SpecHideIface#(3);
  spec_pkg::Item #(spec_pkg::WIDE_CFG) item;
endclass

class SpecBox #(
    type U = int
);
  typedef Wrapper#(int) spec_pkg;
  U value;
endclass

// A typedef in the class a specialization is passed to does not hide the package
class SpecArgUser extends Base #(int);
  SpecBox #(spec_pkg::Item #(spec_pkg::WIDE_CFG)) box;
endclass

class SpecHolder;
  class Item #(
      int N = 1
  );
    localparam int WIDTH = N;
    logic [N-1:0] data;
  endclass
endclass

class SpecEnclosing;
  typedef SpecHolder spec_pkg;
  // The enclosing class's typedef, not the package, qualifies the specialization
  class Inner #(
      type T = SpecRoot
  ) extends T;
    spec_pkg::Item #(5) item;
  endclass
endclass

// A scope through a specialization names the package when no base class declares it
class SpecScopeUser extends Base #(int);
  spec_pkg::Item #(spec_pkg::WIDE_CFG)::data_t value;
  function int width();
    return spec_pkg::Item#(spec_pkg::WIDE_CFG)::width();
  endfunction
endclass

class SpecNestedHolder;
  class spec_pkg;
    class Item #(
        int N = 1
    );
      logic [N-1:0] data;
    endclass
  endclass
  // The enclosing class's nested class, not the package, qualifies the specialization
  class Inner #(
      type T = SpecRoot
  ) extends T;
    spec_pkg::Item #(6) item;
  endclass
endclass

class SpecPortHolder;
  class Item #(
      spec_pkg::cfg_t CFG = spec_pkg::DEFAULT_CFG
  );
    localparam int W = CFG.width + 100;
    logic [CFG.width-1:0] data;
    static function int width();
      return CFG.width;
    endfunction
  endclass
endclass

class SpecPortBase #(
    type T = int
);
  typedef SpecPortHolder spec_pkg;
endclass

// A class's header precedes its base classes, so 'implements' arguments name the package
class SpecImplementsHeader extends SpecPortBase #(int)
    implements spec_pkg::Ifc#(spec_pkg::Item#(spec_pkg::WIDE_CFG)::W);
endclass

class SpecLocalPortUser #(
    localparam int W = spec_pkg::Item#(spec_pkg::WIDE_CFG)::W
) extends SpecPortBase #(int);
endclass

// A parameter port from an included file
class SpecIncludePortUser #(
    `include "t_class_inherited_typedef_port_inc.vh"
) extends SpecPortBase #(int);
endclass

// Specializations in parameter ports, which precede 'extends'
class SpecPortUser #(
    type T = spec_pkg::Item#(spec_pkg::WIDE_CFG),
    int W = spec_pkg::Item#(spec_pkg::WIDE_CFG)::width()
) extends SpecPortBase #(int);
  T item;
endclass

typedef SpecHolder spec_holder_t;

class SpecSameBase #(
    type T = int
);
  typedef SpecHolder spec_holder_t;
endclass

// A base class typedef naming the class the qualifier resolved to does not hide it
class SpecSameUser extends SpecSameBase #(int);
  spec_holder_t::Item #(9) item;
endclass

class SpecEarlyBase #(
    type T = int
);
  typedef SpecEarlyOuter#(1)::Local scope_t;
endclass

class SpecEarlyOuter #(
    int K = 1
);
  class Local;
    class Item #(
        int N = 1
    );
      localparam int W = N + 4000;
    endclass
  endclass
  typedef Local scope_t;
  // A base class declared earlier names the same class
  class Inner extends SpecEarlyBase #(int);
    function int width();
      return scope_t::Item#(3)::W;
    endfunction
  endclass
  Inner inner;
endclass

class SpecTypeArgBase #(
    type Local = int
);
endclass

class SpecTypeArgOuter #(
    int K = 1
);
  class Local;
    class Item #(
        int N = 1
    );
      localparam int W = N + 5000;
    endclass
  endclass
  // A base class type parameter naming the same class
  class Inner extends SpecTypeArgBase #(Local);
    function int width();
      return Local::Item#(3)::W;
    endfunction
  endclass
  Inner inner;
endclass

class SpecInnerBase #(
    type T = int
);
  class Inner;
    class Item #(
        int N = 1
    );
    endclass
  endclass
endclass

// Class templates never specialized are not elaborated
class SpecUnusedUser #(
    type T = int
) extends SpecInnerBase #(T);
  Inner::Item #(3) item;
endclass

class SpecUnusedMixin #(
    type T = SpecRoot
) extends T;
  Inner::Item #(3) item;
endclass

class SpecOuter #(
    int K = 1
);
  class Local;
    class Item #(
        int N = 1
    );
      localparam int W = N + 3000;
    endclass
  endclass
  typedef Local scope_t;
  // A base class typedef naming the same class
  class Inner extends SpecOuterBase #(int);
    function int width();
      return scope_t::Item#(3)::W;
    endfunction
  endclass
  Inner inner;
endclass

class SpecOuterBase #(
    type T = int
);
  typedef SpecOuter#(1)::Local scope_t;
endclass

class SpecWrap #(
    type T = int
);
  class Item #(
      int N = 1
  );
    localparam int W = N + 3000;
  endclass
endclass

typedef SpecWrap#(int) spec_wrap_t;

class SpecWrapBase #(
    type T = int
);
  typedef SpecWrap#(int) spec_wrap_t;
endclass

// A base class typedef naming the same specialization
class SpecWrapUser extends SpecWrapBase #(int);
  function int width();
    return spec_wrap_t::Item#(3)::W;
  endfunction
endclass

class SpecOtherHolder;
  class Item #(
      int N = 1
  );
    logic [N+19:0] data;
  endclass
endclass

class SpecOtherBase #(
    type T = int
);
  typedef SpecOtherHolder spec_first_t;
endclass

class SpecFirstBase #(
    type T = int
);
  typedef SpecHolder spec_first_t;
endclass

typedef SpecHolder spec_first_t;

class SpecFirstOuter extends SpecOtherBase #(int);
  // The nearest base class declaration binds, naming the class the qualifier resolved to
  class Inner extends SpecFirstBase #(int);
    spec_first_t::Item #(6) item;
  endclass
endclass

class SpecLocalFirstBase #(
    type T = int
);
  local int spec_first_t;
endclass

class SpecOwnOuter extends SpecOtherBase #(int);
  typedef SpecHolder spec_first_t;
  // An enclosing class's own typedef hides what its base classes declare
  class Inner extends SpecLocalFirstBase #(int);
    spec_first_t::Item #(7) item;
  endclass
endclass

class SpecWrapPlainBase;
  typedef SpecWrap#(int) spec_wrap_t;
endclass

class SpecWrapOuter extends SpecWrapPlainBase;
  // A base class typedef naming the specialization an enclosing class inherits
  class Inner extends SpecWrapBase #(int);
    function int width();
      return spec_wrap_t::Item#(4)::W;
    endfunction
  endclass
endclass

// Specializations named apart by a typedef and by a scope
class SpecTwoUser extends Base #(int);
  typedef spec_pkg::Item#(spec_pkg::DEFAULT_CFG) item_t;
  item_t item;
  spec_pkg::Item #(spec_pkg::WIDE_CFG)::data_t wide;
endclass

class SpecTypeofHolderBase;
  static SpecHolder holder;
  typedef type (holder) spec_mixin_t;
endclass

class SpecTypeMixin #(
    type T = int
) extends T;
endclass

typedef SpecHolder spec_mixin_t;

// A typedef of the type of a variable in a base class given by a type parameter
class SpecTypeMixinUser extends SpecTypeMixin #(SpecTypeofHolderBase);
  function int width();
    return spec_mixin_t::Item#(12)::WIDTH;
  endfunction
endclass

class SpecVarHolder;
  int spec_hidden_t;
endclass

class SpecFuncHolder;
  function int spec_hidden_t();
    return 0;
  endfunction
endclass

class SpecEnumHolder;
  typedef enum {spec_hidden_t} kind_t;
endclass

class SpecIntHolder;
  typedef int spec_hidden_t;
endclass

class SpecEventHolder;
  event spec_hidden_t;
endclass

typedef SpecHolder spec_hidden_t;

// Scopes in expressions that members other than a class scope, of a base class given by a
// type parameter, may name
class SpecHiddenUser #(
    type T = int
) extends T;
  function int width();
    return spec_hidden_t::Item#(19)::WIDTH;
  endfunction
endclass

class SpecPkgLocalBase #(
    type T = int
);
  local typedef SpecHolder spec_pkg;
endclass

class SpecHeaderOuter;
  // A class template never specialized, whose header names what its body declares
  class Template #(
      type T = spec_pkg::Item#(spec_pkg::WIDE_CFG)
  ) extends SpecPkgLocalBase #(int);
    int spec_pkg;
    T item;
  endclass
endclass

class SpecHeaderMemberOuter;
  int spec_pkg;
  // A class template never specialized, whose header names what its enclosing class declares
  class Template #(
      type T = spec_pkg::Item#(spec_pkg::WIDE_CFG)
  ) extends SpecPkgLocalBase #(int);
    T item;
  endclass
endclass

class SpecHeaderTypedefRoot #(
    type T = int
);
  typedef SpecHolder spec_pkg;
endclass

class SpecHeaderTypedefOuter extends SpecHeaderTypedefRoot #(int);
  // A class template never specialized, whose header names a class a base of its enclosing class
  // declares
  class Template #(
      type T = spec_pkg::Item#(5)
  ) extends SpecPkgLocalBase #(int);
    T item;
  endclass
endclass

class SpecHeaderOwnBase #(
    type T = int
);
endclass

class SpecHeaderOwnOuter extends SpecHeaderOwnBase #(int);
  // A header names what is outside its class, not a member of the class
  class Template #(
      type T = spec_pkg::Item#(spec_pkg::WIDE_CFG)
  );
    int spec_pkg;
    T item;
  endclass
  typedef Template#()::T item_t;
endclass

class SpecHeaderOther;
  class Item #(
      int N = 1
  );
    localparam int WIDTH = N + 700;
  endclass
endclass

typedef SpecHolder spec_unit_holder;

class SpecHeaderSameRoot #(
    type T = int
);
  typedef SpecHolder spec_unit_holder;
endclass

class SpecHeaderOtherBase #(
    type T = int
);
  typedef SpecHeaderOther spec_unit_holder;
endclass

class SpecHeaderSameOuter extends SpecHeaderSameRoot #(int);
  // A header names what a base of the enclosing class declares, not what its own base does
  class Template #(
      type T = spec_unit_holder::Item#(5)
  ) extends SpecHeaderOtherBase #(int);
    T item;
  endclass
  typedef Template#()::T item_t;
endclass

// A class template never specialized with a typedef of the type of a variable
class SpecTypeofTemplate #(
    int K = 1
) extends SpecLocalFirstBase #(int);
  static SpecHolder holder;
  typedef type (holder) spec_first_t;
  spec_first_t::Item #(15) item;
endclass

package spec_origin_pkg;
  class Box #(
      int W = 1
  );
    bit [W-1:0] v;
  endclass
endpackage

package spec_facade_pkg;
  import spec_origin_pkg::Box;
  export spec_origin_pkg::Box;
endpackage

// A specialization of a class another package exports
class SpecExportUser extends Base #(int);
  typedef spec_facade_pkg::Box#(23) box_t;
  box_t box;
endclass

module spec_mod #(
    int K = 1
);
  class Holder;
    class Item #(
        int N = 1
    );
      localparam int W = N + K * 100;
    endclass
  endclass
  class HolderBase #(
      type T = int
  );
    typedef Holder holder_t;
  endclass
  typedef Holder holder_t;
  // A base class typedef naming the same class in each instance
  class User extends HolderBase #(int);
    function int width();
      return holder_t::Item#(3)::W;
    endfunction
  endclass
  initial begin
    User user;
    user = new;
    `checkd(user.width(), K * 100 + 3);
  end
endmodule

module t;
  spec_mod #(1) spec_mod1 ();
  spec_mod #(2) spec_mod2 ();
  Leaf::public_t::value_t leaf_value;
  Wide::public_t::value_t wide_value;
  ISecond::public_t::value_t second_value;
  IDeep::public_t::value_t deep_value;

  initial begin
    User u;
    Wide wide;
    Wide2::Inner inner;
    Wide2::InnerShadow shadow;
    DerivedImpl impl;
    impl = new;
    `checkd($bits(impl.private_value), 16);
    `checkd($bits(impl.protected_value), 16);
    u = new;
    wide = new;
    `checkd($bits(wide.value), 64);
    `checkd($bits(wide.protected_value), 64);
    inner = new;
    `checkd($bits(inner.value), 64);
    `checkd($bits(inner.protected_value), 64);
    `checkd($bits(inner.global_value), 8);
    shadow = new;
    `checkd($bits(shadow.value), 16);
    `checkd($bits(u.value), 16);
    `checkd(User::f(), 16);
    `checkd($bits(leaf_value), 16);
    `checkd($bits(wide_value), 64);
    `checkd(Base#(byte)::public_t::width(), 8);
    `checkd(Mid::public_t::width(), 16);
    `checkd(Leaf::public_t::width(), 16);
    `checkd(Wide::public_t::width(), 64);
    `checkd(Shadow::public_t::width(), 32);
    `checkd(Leaf::protectedWidthsMatch(), 1);
    `checkd(Leaf::privateWidth(), 16);
    `checkd($bits(second_value), 32);
    `checkd($bits(deep_value), 16);
    `checkd(ISecond::public_t::width(), 32);
    `checkd(IDeep::public_t::width(), 16);
    `checkd($bits(IUse::value_t), 16);
    begin
      MidUser mid_user;
      mid_user = new;
      `checkd($bits(mid_user.value), 16);
    end
    begin
      ImplHide hide;
      ImplHideExt hide_ext;
      ImplHideSub hide_sub;
      hide = new;
      hide.bag = new;
      `checkd($bits(hide.bag.v), 7);
      hide_ext = new;
      hide_ext.bag = new;
      `checkd($bits(hide_ext.bag.v), 5);
      hide_sub = new;
      hide_sub.other = new;
      `checkd($bits(hide_sub.other.v), 9);
    end
    begin
      SpecDefaultUser default_user;
      default_user = new;
      default_user.item = new;
      `checkd($bits(default_user.item.data), 7);
    end
    begin
      SpecMixinUser mixin_user;
      mixin_user = new;
      mixin_user.item = new;
      mixin_user.wide_item = new;
      `checkd($bits(mixin_user.item.data), 7);
      `checkd($bits(mixin_user.wide_item.data), 15);
    end
    begin
      SpecParamUser param_user;
      param_user = new;
      param_user.item = new;
      `checkd($bits(param_user.item.data), 31);
    end
    begin
      SpecShadowUser shadow_user;
      shadow_user = new;
      `checkd($bits(shadow_user.value), 16);
    end
    begin
      SpecLocalUser local_user;
      local_user = new;
      local_user.item = new;
      `checkd($bits(local_user.item.data), 15);
    end
    begin
      SpecLocalTypeUser local_type_user;
      SpecLocalFuncUser local_func_user;
      local_type_user = new;
      local_type_user.item = new;
      `checkd($bits(local_type_user.item.data), 15);
      local_func_user = new;
      local_func_user.item = new;
      `checkd($bits(local_func_user.item.data), 15);
    end
    begin
      SpecImplUser impl_user;
      impl_user = new;
      impl_user.item = new;
      `checkd($bits(impl_user.item.data), 15);
    end
    begin
      SpecArgUser arg_user;
      arg_user = new;
      arg_user.box = new;
      arg_user.box.value = new;
      `checkd($bits(arg_user.box.value.data), 15);
    end
    begin
      SpecEnclosing::Inner inner;
      inner = new;
      inner.item = new;
      `checkd($bits(inner.item.data), 5);
    end
    `checkd(SpecHeaderSameOuter::item_t::WIDTH, 5);
    `checkd(SpecHeaderOwnOuter::item_t::W, 15);
    begin
      SpecScopeUser scope_user;
      scope_user = new;
      `checkd($bits(scope_user.value), 15);
      `checkd(scope_user.width(), 15);
    end
    begin
      SpecNestedHolder::Inner nested_inner;
      nested_inner = new;
      nested_inner.item = new;
      `checkd($bits(nested_inner.item.data), 6);
    end
    begin
      SpecPortUser port_user;
      port_user = new;
      port_user.item = new;
    end
    begin
      SpecSameUser same_user;
      same_user = new;
      same_user.item = new;
      `checkd($bits(same_user.item.data), 9);
    end
    begin
      SpecImplementsHeader implements_header;
      spec_pkg::Ifc #(15) ifc;
      SpecLocalPortUser local_port_user;
      SpecIncludePortUser include_port_user;
      implements_header = new;
      ifc = implements_header;
      local_port_user = new;
      include_port_user = new;
    end
    begin
      SpecOuter #(1) outer;
      outer = new;
      outer.inner = new;
      `checkd(outer.inner.width(), 3003);
    end
    begin
      SpecWrapUser wrap_user;
      wrap_user = new;
      `checkd(wrap_user.width(), 3003);
    end
    begin
      SpecFirstOuter::Inner first_inner;
      SpecOwnOuter::Inner own_inner;
      first_inner = new;
      first_inner.item = new;
      own_inner = new;
      own_inner.item = new;
      `checkd($bits(first_inner.item.data), 6);
      `checkd($bits(own_inner.item.data), 7);
    end
    begin
      SpecEarlyOuter #(1) early_outer;
      SpecTypeArgOuter #(1) type_arg_outer;
      early_outer = new;
      early_outer.inner = new;
      type_arg_outer = new;
      type_arg_outer.inner = new;
      `checkd(early_outer.inner.width(), 4003);
      `checkd(type_arg_outer.inner.width(), 5003);
    end
    begin
      SpecImplLocalUser impl_local_user;
      impl_local_user = new;
      impl_local_user.item = new;
      `checkd($bits(impl_local_user.item.data), 15);
    end
    begin
      SpecWrapOuter::Inner wrap_inner;
      wrap_inner = new;
      `checkd(wrap_inner.width(), 3004);
    end
    begin
      SpecTwoUser two_user;
      two_user = new;
      two_user.item = new;
      `checkd($bits(two_user.item.data), 7);
      `checkd($bits(two_user.wide), 15);
    end
    begin
      SpecTypeMixinUser type_mixin_user;
      type_mixin_user = new;
      `checkd(type_mixin_user.width(), 12);
    end
    begin
      SpecHiddenUser #(SpecVarHolder) var_user;
      SpecHiddenUser #(SpecFuncHolder) func_user;
      SpecHiddenUser #(SpecEnumHolder) enum_user;
      SpecHiddenUser #(SpecIntHolder) int_user;
      SpecHiddenUser #(SpecEventHolder) event_user;
      var_user = new;
      func_user = new;
      enum_user = new;
      int_user = new;
      event_user = new;
      void'(var_user.width());
      void'(func_user.width());
      void'(enum_user.width());
      void'(int_user.width());
      void'(event_user.width());
    end
    begin
      SpecExportUser export_user;
      export_user = new;
      export_user.box = new;
      `checkd($bits(export_user.box.v), 23);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
