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

// Package with the same name as an inherited class scope
package scope_t;
  localparam int P = 29;
  int s = 129;
  function automatic int f();
    return 229;
  endfunction
  class Inner;
    typedef logic [2:0] value_t;
    static function int g();
      return 3;
    endfunction
  endclass
  class Box #(int W = 1);
    typedef logic [W-1:0] value_t;
    static function int w();
      return W;
    endfunction
  endclass
endpackage

class Scope #(int N = 1);
  localparam int P = N;
  static int s = 100 + N;
  static function int f();
    return 200 + N;
  endfunction
  class Inner;
    typedef logic [N+1:0] value_t;
    static function int g();
      return N + 2;
    endfunction
  endclass
endclass

class ScopeBase #(int N = 1);
  typedef Scope#(N) scope_t;
endclass

// Inherited scope_t hides package scope_t in types and expressions
class ScopeUser extends ScopeBase#(11);
  typedef scope_t::Inner::value_t inner_value_t;
  static function int param();
    return scope_t::P;
  endfunction
  static function int func();
    return scope_t::f();
  endfunction
  static function int innerFunc();
    return scope_t::Inner::g();
  endfunction
  static function int innerWidth();
    return $bits(inner_value_t);
  endfunction
  static function int readStatic();
    return scope_t::s;
  endfunction
  static function void writeStatic(int value);
    scope_t::s = value;
  endfunction
  class Nested;
    static function int func();
      return scope_t::f();
    endfunction
  endclass
endclass

class ScopeMid extends ScopeBase#(5);
endclass

class ScopeLeaf extends ScopeMid;
  static function int func();
    return scope_t::f();
  endfunction
endclass

// No inherited scope_t, so package scope_t is used
class ScopePkgUser extends Base#(int);
  typedef scope_t::Inner::value_t inner_value_t;
  typedef scope_t::Box#(7)::value_t box_value_t;
  static function int func();
    return scope_t::f() + scope_t::Inner::g();
  endfunction
  static function int innerWidth();
    return $bits(inner_value_t);
  endfunction
  static function int boxWidth();
    return $bits(box_value_t) + scope_t::Box#(9)::w();
  endfunction
endclass

typedef Base#(int) scope_base_t;

class ScopeGeneric #(type B = scope_base_t) extends B;
  static function int boxWidth();
    return scope_t::Box#(9)::w();
  endfunction
endclass

// Package and class scopes that agree, so only acceptance is checked
package scope2_t;
  localparam int P = 7;
  typedef byte value_t;
  class Box #(int W = 1);
    typedef logic [W-1:0] value_t;
    static function int w();
      return W;
    endfunction
  endclass
endpackage

class Scope2;
  localparam int P = 7;
  typedef byte value_t;
  class Box #(int W = 1);
    typedef logic [W-1:0] value_t;
    static function int w();
      return W;
    endfunction
  endclass
endclass

class Scope2Base #(int N = 1);
  typedef Scope2 scope2_t;
endclass

class Scope2Sink #(int N = 1, type T = int);
  localparam int P = N;
  static function int bits();
    return $bits(T);
  endfunction
endclass

class Scope2User extends Scope2Base#(2);
  typedef scope2_t::Box#(5)::value_t box_value_t;
  typedef Scope2Sink#(scope2_t::P, scope2_t::value_t) sink_t;
  static function int boxSum();
    return $bits(box_value_t) + scope2_t::Box#(9)::w();
  endfunction
  static function int sinkSum();
    return sink_t::P + sink_t::bits();
  endfunction
endclass

// A local typedef in a base class does not hide a package
class ScopeLocalBase #(int N = 1);
  local typedef Scope#(N) scope_t;
endclass

class ScopeLocalUser extends ScopeLocalBase#(3);
  static function int func();
    return scope_t::f();
  endfunction
endclass

// An inherited type parameter given a class hides a package
class ScopeTypeBase #(type scope_t = struct packed {int x;});
endclass

class ScopeTypeUser extends ScopeTypeBase#(Scope#(6));
  static function int func();
    return scope_t::f();
  endfunction
endclass

module t;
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
    `checkd(ScopeUser::param(), 11);
    `checkd(ScopeUser::func(), 211);
    `checkd(ScopeUser::innerFunc(), 13);
    `checkd(ScopeUser::innerWidth(), 13);
    `checkd(ScopeUser::readStatic(), 111);
    ScopeUser::writeStatic(477);
    `checkd(Scope#(11)::s, 477);
    `checkd(scope_t::s, 129);
    `checkd(ScopeUser::Nested::func(), 211);
    `checkd(ScopeLeaf::func(), 205);
    `checkd(ScopePkgUser::func(), 232);
    `checkd(ScopePkgUser::innerWidth(), 3);
    `checkd(ScopePkgUser::boxWidth(), 16);
    `checkd(ScopeGeneric#()::boxWidth(), 9);
    `checkd(Scope2User::boxSum(), 14);
    `checkd(Scope2User::sinkSum(), 15);
    `checkd(ScopeLocalUser::func(), 229);
    `checkd(ScopeTypeUser::func(), 206);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
