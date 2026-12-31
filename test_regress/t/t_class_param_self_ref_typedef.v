// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 8.25.1: inside a parameterized class, a bare class name used
// without #() denotes the current specialization. A typedef reached through
// such a self reference must resolve against the specialization's type
// parameters, not the template's defaults. Covers both a typedef declared in
// the class itself and one inherited from a base class.
// With a parameter list, or through a typedef, the name denotes that
// specialization instead, the default one for #(), also in out-of-block
// methods. A bare reference from a nested class denotes the specialization
// enclosing it.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

package pkg;
  class item_base #(
      type DATA = int
  );
    DATA value;
  endclass

  class holder #(
      type FIN = int
  );
    typedef item_base#(FIN) my_item_t;

    virtual function holder::my_item_t get_bare();
      my_item_t item;
      return item;
    endfunction
  endclass

  // Same, but the typedef is inherited from a base class instead.
  class base_holder #(
      type FIN = int
  );
    typedef item_base#(FIN) my_item_t;
  endclass

  class derived #(
      type FIN = int
  ) extends base_holder #(FIN);
    virtual function derived::my_item_t get_bare();
      my_item_t item;
      return item;
    endfunction
  endclass
endpackage

// Another class of the same name
package srp;
  class sr;
    typedef logic [2:0] T;
  endclass
endpackage

// Through a typedef of the class, and from a nested class, also when the class names
// another specialization
class sr #(
    int K = 5
);
  typedef logic [K-1:0] T;
  typedef sr#() D;
  typedef sr B;
  typedef sr#(8) E;
  D::T vd;
  B::T vb;
  E::T ve;
  sr#()::T va;
  sr#(.K(K))::T vi;
  sr#(2)::T v2;
  srp::sr::T vo;
  class N;
    sr::T vn;
    sr#()::T vnd;
    srp::sr::T vno;
  endclass
  N n = new;
endclass

// Inside each class, its own name is the current specialization, and with #() the default one
class Base #(
    int W = 3
);
  typedef logic [W-1:0] T;
  function int baseCur();
    return $bits(Base::T);
  endfunction
  function int baseDef();
    return $bits(Base#()::T);
  endfunction
endclass

class Mid #(
    type P = Base,
    int W = 5
) extends P;
  typedef logic [W-1:0] T;
  function int midCur();
    return $bits(Mid::T);
  endfunction
  function int midDef();
    return $bits(Mid#()::T);
  endfunction
endclass

class Cls #(
    type P = Mid,
    int W = 9
) extends P;
  typedef logic [W-1:0] T;
  function int clsCur();
    return $bits(Cls::T);
  endfunction
  function int clsDef();
    return $bits(Cls#()::T);
  endfunction
endclass

class Sub #(
    type P = Cls
) extends P;
  function int subCur();
    return $bits(Sub::T);
  endfunction
  function int subDef();
    return $bits(Sub#()::T);
  endfunction
endclass

// Through its own name a class reaches its current specialization, through #() the default one
class EnumBase #(
    int W = 3
);
  typedef enum logic [W-1:0] {
    A = 1,
    B = W'(W)
  } E;
  localparam int P = W * 2;
  static function int f();
    return W + 10;
  endfunction
  function int curItem();
    return int'(EnumBase::B);
  endfunction
  function int defItem();
    return int'(EnumBase#()::B);
  endfunction
  function int curSize();
    return $bits(EnumBase::E);
  endfunction
  function int defSize();
    return $bits(EnumBase#()::E);
  endfunction
  function int curParam();
    return EnumBase::P;
  endfunction
  function int defParam();
    return EnumBase#()::P;
  endfunction
  function int curFunc();
    return EnumBase::f();
  endfunction
  function int defFunc();
    return EnumBase#()::f();
  endfunction
  extern function int g(EnumBase#()::E e, int p = EnumBase#()::P);
endclass

function int EnumBase::g(EnumBase#()::E e, int p = EnumBase#()::P);
  return $bits(e) * 100 + p;
endfunction

class ParamCls #(
    type T = EnumBase,
    int W = 5
) extends T;
  localparam int Q = W * 3;
  function int curParam2();
    return ParamCls::Q;
  endfunction
  function int defParam2();
    return ParamCls#()::Q;
  endfunction
endclass

module t;
  import pkg::*;

  // Non-default parameters, so the specialization differs from the template
  // default and the bug is observable.
  holder #(byte) h;
  derived #(shortint) d;

  initial begin
    automatic holder #(byte)::my_item_t got;
    automatic derived #(shortint)::my_item_t got_inherited;
    h = new;
    got = h.get_bare();
    `checkd($bits(got.value), 8);
    d = new;
    got_inherited = d.get_bare();
    `checkd($bits(got_inherited.value), 16);
  end

  // Through a typedef, and from a nested class
  initial begin
    automatic sr #(13) s = new;
    `checkd($bits(s.vd), 5);
    `checkd($bits(s.vb), 5);
    `checkd($bits(s.n.vn), 13);
    `checkd($bits(s.n.vnd), 5);
    `checkd($bits(s.ve), 8);
    `checkd($bits(s.va), 5);
    `checkd($bits(s.vi), 13);
    `checkd($bits(s.v2), 2);
    `checkd($bits(s.vo), 3);
    `checkd($bits(s.n.vno), 3);
  end

  initial begin
    Sub s0;
    Sub #(Cls #(Mid #(Base #(4), 6), 10)) s1;
    Sub #(Cls #(Mid #(Base #(2), 7), 11)) s2;
    s0 = new;
    s1 = new;
    s2 = new;
    `checkd(s0.baseCur(), 3);
    `checkd(s0.midCur(), 5);
    `checkd(s0.clsCur(), 9);
    `checkd(s0.subCur(), 9);
    `checkd(s1.baseCur(), 4);
    `checkd(s1.midCur(), 6);
    `checkd(s1.clsCur(), 10);
    `checkd(s1.subCur(), 10);
    `checkd(s2.baseCur(), 2);
    `checkd(s2.midCur(), 7);
    `checkd(s2.clsCur(), 11);
    `checkd(s2.subCur(), 11);
    // The default specialization, whichever specialization asks
    `checkd(s1.baseDef(), 3);
    `checkd(s1.midDef(), 5);
    `checkd(s1.clsDef(), 9);
    `checkd(s1.subDef(), 9);
    `checkd(s2.baseDef(), 3);
    `checkd(s2.midDef(), 5);
    `checkd(s2.clsDef(), 9);
    `checkd(s2.subDef(), 9);
  end

  initial begin
    EnumBase b0;
    EnumBase #(4) b1;
    ParamCls #(EnumBase #(6), 7) c1;
    b0 = new;
    b1 = new;
    c1 = new;
    `checkd(b0.curItem(), 3);
    `checkd(b0.curSize(), 3);
    `checkd(b0.curParam(), 6);
    `checkd(b0.curFunc(), 13);
    `checkd(b1.curItem(), 4);
    `checkd(b1.defItem(), 3);
    `checkd(b1.curSize(), 4);
    `checkd(b1.defSize(), 3);
    `checkd(b1.curParam(), 8);
    `checkd(b1.defParam(), 6);
    `checkd(b1.curFunc(), 14);
    `checkd(b1.defFunc(), 13);
    // The argument and its default are of the default specialization
    `checkd(b1.g(EnumBase#()::A), 306);
    `checkd(b1.g(EnumBase#()::A, 1), 301);
    `checkd(c1.curItem(), 6);
    `checkd(c1.defItem(), 3);
    `checkd(c1.curParam2(), 21);
    `checkd(c1.defParam2(), 15);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
