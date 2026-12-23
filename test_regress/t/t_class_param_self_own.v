// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inside the class, its own types are one type with those named through its own
// specialization, also when it names another specialization of itself
class S #(int W = 5);
  typedef enum logic [W-1:0] {
    SA = 1,
    SB = 2
  } T;
  typedef S#(9) O;
  typedef S#(.W(W))::T named_t;
  T x;
  S#(W)::T y;
  named_t z;
  O::T o;
  function void copy();
    y = S#(W)::SB;
    x = y;
    z = x;
    y = z;
  endfunction
  function S#(W)::T get();
    return x;
  endfunction
endclass

// The same through a typedef of itself
class S2 #(int W = 5);
  typedef enum logic [W-1:0] {
    SA = 1,
    SB = 2
  } T;
  typedef S2#(9) O;
  typedef S2#(W) self_t;
  T x;
  self_t::T a;
  function void copy();
    a = self_t::SB;
    x = a;
  endfunction
endclass

// A type reached through a type parameter names the class the parameter is bound to, also in
// a class nested in a specialization of that class
class R #(int W = 5);
  typedef bit [W-1:0] T;
  typedef enum logic [W-1:0] {
    RA = 1,
    RB = 2
  } E;
  typedef R T2;
  T2::T dflt;
  static function int width();
    return W;
  endfunction
  class N #(type P = R#(9));
    typedef P::T pt_t;
    typedef P::E pe_t;
    pt_t x;
    typedef type(P::T) U;
    U u;
    pe_t e;
    class M #(type Q = P);
      typedef Q::T qt_t;
      qt_t y;
    endclass
    M #() m;
    function new();
      m = new;
    endfunction
    function int pw();
      return P::width();
    endfunction
    static function pt_t ones();
      return '1;
    endfunction
  endclass
  N #() n;
  N #(R#(11)) n11;
  N #(R#(W)) nw;
  function new();
    n = new;
    n11 = new;
    nw = new;
  endfunction
endclass

// A typedef of its own default specialization leaves a class's own types its own
class DT #(int K = 12);
  typedef logic [K-1:0] w_t;
  typedef DT#() D;
  w_t own_w;
  DT#()::w_t def_w;
endclass

// As uvm_callbacks: a typedef of itself beside a specialization with other parameters
class cb_base;
endclass
class cb_derived extends cb_base;
endclass
class cbs #(
    type T = int,
    type CB = cb_base
);
  typedef cbs#(T, CB) this_type;
  typedef enum {
    KA,
    KB
  } kind_e;
  static this_type m_inst;
  static cbs#(T, cb_base) m_base;
  kind_e k;
  this_type::kind_e k2;
  static function this_type get();
    if (m_inst == null) m_inst = new;
    return m_inst;
  endfunction
  static function cbs#(T, cb_base) get_base();
    if (m_base == null) m_base = new;
    return m_base;
  endfunction
  function void copy();
    k2 = KB;
    k = k2;
  endfunction
endclass

// Its own types stay its own in a class nested in it that names another specialization of it
class NC #(int W = 5);
  typedef logic [W-1:0] T;
  typedef struct packed {
    T f;
    logic g;
  } P;
  typedef NC#(4) me;
  T own;
  class N;
    typedef NC#(6) O;
    T x;
    P p;
    O::T o;
  endclass
  N n;
  function new();
    n = new;
  endfunction
endclass

// A type of a class bound to a type parameter stays that one where the class or module with the
// parameter names another specialization of the first class
class HO #(type P = int);
  typedef S#(9) O;
  P x;
  O::T o;
endclass
class HC #(int W = 5) extends S#(W);
  HO #(T) inherited;
  function new();
    inherited = new;
  endfunction
  function void set(T v);
    inherited.x = v;
  endfunction
endclass
module sub #(
    parameter type P = int
) (
    output int bits
);
  typedef S#(9) O;
  P x;
  O::T o;
  initial bits = $bits(x) * 100 + $bits(o);
endmodule

module t;
  int sub_bits;
  sub #(S#(13)::T) sub_i (sub_bits);

  initial begin
    NC #(13) nc13;
    NC #(4) nc4;
    HO #(S#(13)::T) ho;
    HC #(13) hc;
    nc13 = new;
    nc4 = new;
    ho = new;
    hc = new;
    nc13.n.x = '1;
    `checkd(nc13.n.x, 8191);
    `checkd($bits(nc13.own), 13);
    `checkd($bits(nc13.n.p), 14);
    `checkd($bits(nc13.n.o), 6);
    `checkd($bits(nc4.n.x), 4);
    `checkd($bits(nc4.n.p), 5);
    ho.x = S#(13)::SB;
    `checkd(ho.x, 2);
    `checkd($bits(ho.x), 13);
    `checkd($bits(ho.o), 9);
    hc.set(S#(13)::SB);
    `checkd(hc.inherited.x, 2);
    `checkd($bits(hc.inherited.x), 13);
    #1 `checkd(sub_bits, 1309);
  end

  initial begin
    R #(13) r;
    DT #(25) dt;
    r = new;
    dt = new;
    r.n.e = R#(9)::RB;
    `checkd($bits(r.n.x), 9);
    `checkd($bits(r.n.e), 9);
    `checkd(r.n.e, 2);
    `checkd($bits(r.n.m.y), 9);
    `checkd(r.n.pw(), 9);
    `checkd(r.n.ones(), 511);
    `checkd($bits(r.n11.x), 11);
    `checkd($bits(r.n.u), 9);
    `checkd($bits(r.n11.u), 11);
    `checkd($bits(r.nw.x), 13);
    `checkd($bits(r.dflt), 5);
    `checkd($bits(dt.own_w), 25);
    `checkd($bits(dt.def_w), 12);
  end

  initial begin
    S #(13) s;
    S2 #(13) s2;
    cbs #(int, cb_derived) a;
    cbs #(int, cb_base) b;
    s = new;
    s.copy();
    `checkd(s.x, 2);
    `checkd(s.get(), 2);
    `checkd($bits(s.x), 13);
    `checkd($bits(s.y), 13);
    `checkd($bits(s.z), 13);
    `checkd($bits(s.o), 9);
    s2 = new;
    s2.copy();
    `checkd(s2.x, 2);
    `checkd($bits(s2.x), 13);
    a = cbs#(int, cb_derived)::get();
    b = cbs#(int, cb_derived)::get_base();
    a.copy();
    b.copy();
    `checkd(a.k, 1);
    `checkd(b.k, 1);
  end

  initial begin
    #2 $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
