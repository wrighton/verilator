// DESCRIPTION: Verilator: Specialization qualified by a name an inherited typedef hides
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package scope_pkg;
  class Item #(
      int N = 1
  );
    typedef bit [N-1:0] t;
  endclass
endpackage

class Holder;
  class Item #(
      int N = 1
  );
    typedef bit [N-1:0] t;
  endclass
endclass

class Base #(
    type T = int
);
  typedef Holder scope_pkg;
endclass

class Derived extends Base #(int);
  scope_pkg::Item #(3) item;
endclass

class Middle extends Base #(int);
endclass

class GrandChild extends Middle;
  scope_pkg::Item #(6) item;
endclass

class Outer extends Base #(int);
  class Inner;
    scope_pkg::Item #(7) item;
  endclass
endclass

class ArgBox #(
    type U = int
);
  U value;
endclass

// Specialized first where the package is named
typedef ArgBox#(scope_pkg::Item#(8)) arg_box_t;

class ArgUser extends Base #(int);
  ArgBox #(scope_pkg::Item #(8)) box;
endclass

class NestBase #(
    int K = 1
);
  class scope_pkg;
    class Item #(
        int N = 1
    );
    endclass
  endclass
endclass

class NestUser extends NestBase #(1);
  scope_pkg::Item #(9) item;
endclass

class LocalBase #(
    int N = 1
);
  local int scope_pkg;
endclass

class LocalOuter extends Base #(int);
  class Inner extends LocalBase #(2);
    scope_pkg::Item #(11) item;
  endclass
endclass

class ScopeTypeUser extends Base #(int);
  scope_pkg::Item #(12)::t value;
endclass

class ScopeExprUser extends Base #(int);
  function int f();
    return scope_pkg::Item#(13)::N;
  endfunction
endclass

class PortOuter extends Base #(int);
  class Inner #(
      type X = scope_pkg::Item#(14)
  );
  endclass
  Inner inner;
endclass

class LocalparamUser extends Base #(int);
  localparam type item_t = scope_pkg::Item#(15);
endclass

class Enclosing #(
    int N = 1
);
  class Local;
    class Item #(
        int K = 7
    );
    endclass
  endclass
  typedef Local scope_pkg;
  // The enclosing class's typedef, which a base class declares otherwise
  class Inner extends Base #(int);
    scope_pkg::Item #(16) item;
  endclass
  Inner inner;
endclass

class LocalMid #(
    type T = int
) extends Base #(T);
  local typedef int scope_pkg;
endclass

// A public typedef beneath a local one
class LocalMidUser extends LocalMid #(int);
  function int f();
    return scope_pkg::Item#(17)::N;
  endfunction
endclass

class TypeParamBase #(
    type scope_pkg = Holder
);
endclass

// An inherited type parameter
class TypeParamUser extends TypeParamBase #(Holder);
  scope_pkg::Item #(18) item;
endclass

// A class header from an included file
class IncludeHeaderUser #(
    int K = 1
)
`include "t_class_inherited_typedef_unsup_inc.vh"
  localparam type item_t = scope_pkg::Item#(19);
endclass

class LocalVarMid #(
    int K = 1
) extends Base #(int);
  local int scope_pkg;
endclass

// A typedef beneath a local variable
class LocalVarMidUser extends LocalVarMid #(2);
  scope_pkg::Item #(20) item;
endclass

class LocalStaticMid #(
    int K = 1
) extends Base #(int);
  local static int scope_pkg;
endclass

class LocalStaticMidUser extends LocalStaticMid #(2);
  typedef scope_pkg::Item#(21)::t item_t;
endclass

class LocalFuncMid #(
    int K = 1
) extends Base #(int);
  local function void scope_pkg();
  endfunction
endclass

class LocalFuncMidUser extends LocalFuncMid #(2);
  function int f();
    return $bits(scope_pkg::Item#(22)::t);
  endfunction
endclass

class Plain;
endclass

class Root;
  typedef Holder scope_pkg;
endclass

// A base given by a type parameter
class Mixin #(
    type T = Root
) extends T;
  scope_pkg::Item #(4) item;
endclass

class TypeOfBase #(
    int K = 1
);
  static Holder holder;
  typedef type (holder) scope_pkg;
endclass

class TypeOfUser extends TypeOfBase #(1);
  scope_pkg::Item #(5) item;
endclass

interface class VisibleIface #(
    int K = 1
);
  typedef Holder scope_pkg;
endclass

interface class IntIface #(
    int K = 1
);
  typedef int scope_pkg;
endclass

// A typedef in a later base, beneath a non-class one in an earlier base
interface class IntTwoIface extends IntIface#(1), VisibleIface#(1);
  typedef scope_pkg::Item#(27) item_t;
endclass

class Wrap #(
    type T = int
);
  class Item #(
      int N = 1
  );
    localparam int W = N;
  endclass
endclass

class WrapPlainBase;
  typedef Wrap#(int) wrap_t;
endclass

class WrapBase #(
    type T = int
);
  typedef Wrap#(byte) wrap_t;
endclass

class WrapOuter extends WrapPlainBase;
  // A base class typedef naming another specialization than an enclosing class inherits
  class Inner extends WrapBase #(int);
    function int f();
      return wrap_t::Item#(25)::W;
    endfunction
  endclass
endclass

class TypeofCallBase #(
    type T = int
);
  static function Holder holder_f();
    return null;
  endfunction
  typedef type (holder_f()) scope_pkg;
endclass

// A typedef of the type of a call naming another class
class TypeofCallUser extends TypeofCallBase #(int);
  scope_pkg::Item #(29) item;
endclass

module t;
  Derived d;
  Mixin m;
  TypeOfUser u;
  GrandChild g;
  Outer::Inner inner;
  ArgUser a;
  NestUser n;
  arg_box_t arg_box;
  LocalOuter::Inner local_inner;
  ScopeTypeUser scope_type_user;
  ScopeExprUser scope_expr_user;
  Mixin #(Plain) clean_mixin;
  PortOuter port_outer;
  LocalparamUser localparam_user;
  Enclosing #(3) enclosing;
  LocalMidUser local_mid_user;
  TypeParamUser type_param_user;
  IncludeHeaderUser include_header_user;
  LocalVarMidUser local_var_mid_user;
  LocalStaticMidUser local_static_mid_user;
  LocalFuncMidUser local_func_mid_user;
  IntTwoIface::item_t int_two_iface_item;
  TypeofCallUser typeof_call_user;
  WrapOuter::Inner wrap_inner;
endmodule
