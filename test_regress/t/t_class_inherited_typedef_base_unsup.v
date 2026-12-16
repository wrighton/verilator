// DESCRIPTION: Verilator: Specialization qualified by a name resolved in another scope later
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Holder;
  class Item #(
      int N = 1
  );
  endclass
endclass

class Base #(
    type T = int
);
  typedef Holder scope_name;
endclass

class Derived extends Base #(int);
  scope_name::Item #(3) item;
endclass

package typeof_name;
  class Item #(
      int N = 1
  );
  endclass
endpackage

class LocalNameBase #(
    type T = int
);
  local int typeof_name;
endclass

class TypeofLocalUser extends LocalNameBase #(int);
  static Holder holder;
  // A nearer typedef of the type of a variable
  function void f();
    typedef type (holder) typeof_name;
    typeof_name::Item #(26) item;
  endfunction
endclass

class OwnTypeofUser extends Base #(int);
  static Holder holder;
  typedef type (holder) typeof_name;
  typeof_name::Item #(24) item;
endclass

// A nearer type parameter of the type of a variable
class OwnTypeParamUser extends LocalNameBase #(int);
  static Holder holder;
  localparam type typeof_name = type (holder);
  typeof_name::Item #(25) item;
endclass

class TypeOfBase #(
    int K = 1
);
  static Holder holder;
  typedef type (holder) typeof_name;
endclass

class TypeOfUser extends TypeOfBase #(1);
  typeof_name::Item #(5) item;
endclass

interface class VisibleIface #(
    int K = 1
);
  typedef Holder typeof_name;
endclass

interface class IntIface #(
    int K = 1
);
  typedef int typeof_name;
endclass

// A typedef in a later base, beneath a non-class one in an earlier base
interface class IntTwoIface extends IntIface#(1), VisibleIface#(1);
  typedef typeof_name::Item#(27) item_t;
endclass

class TypeofCallBase #(
    type T = int
);
  static function Holder holder_f();
    return null;
  endfunction
  typedef type (holder_f()) typeof_name;
endclass

// A typedef of the type of a call naming another class
class TypeofCallUser extends TypeofCallBase #(int);
  typeof_name::Item #(29) item;
endclass

class VarBase #(
    type T = int
);
  int typeof_name;
endclass

class FuncBase #(
    type T = int
);
  function int typeof_name();
    return 0;
  endfunction
endclass

class EnumBase #(
    type T = int
);
  typedef enum {typeof_name} kind_t;
endclass

class ParamBase #(
    type T = int
);
  localparam int typeof_name = 1;
endclass

// Base class members other than a class scope
class VarUser extends VarBase #(int);
  typeof_name::Item #(30) item;
endclass

class FuncUser extends FuncBase #(int);
  typeof_name::Item #(31) item;
endclass

class EnumUser extends EnumBase #(int);
  typeof_name::Item #(32) item;
endclass

class ParamUser extends ParamBase #(int);
  typeof_name::Item #(33) item;
endclass

class BaseOnlyOuter extends Base #(int);
  // A qualifier only an enclosing class's base classes declare
  class Inner;
    scope_name::Item #(27) item;
  endclass
endclass

class TypeParamBase #(
    type T = int
);
  static Holder holder;
  localparam type typeof_name = type (holder);
endclass

// A base class type parameter of the type of a variable
class TypeParamUser extends TypeParamBase #(int);
  typeof_name::Item #(28) item;
endclass

module t;
  Derived d;
  TypeofLocalUser typeof_local_user;
  OwnTypeofUser own_typeof_user;
  OwnTypeParamUser own_type_param_user;
  TypeOfUser typeof_user;
  IntTwoIface::item_t int_two_iface_item;
  TypeofCallUser typeof_call_user;
  VarUser var_user;
  FuncUser func_user;
  EnumUser enum_user;
  ParamUser param_user;
  BaseOnlyOuter::Inner base_only_inner;
  TypeParamUser type_param_user;
endmodule
