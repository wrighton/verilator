// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A call of a virtual method runs the implementation the object selects (IEEE 1800-2023 8.20),
// and the operands of operators that do not short-circuit are evaluated even when the result
// does not depend on them (IEEE 1800-2023 11.3.5)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pkg;
  int hits;
endpackage

class Base;
  virtual function int f(int d);
    return d;
  endfunction
  // Not virtual, but calls a virtual method of this object
  function int g(int d);
    return f(d) * 0;
  endfunction
  function int g_this(int d);
    return this.f(d) & 0;
  endfunction
endclass

class Mid extends Base;
endclass

class Hot extends Mid;
  // An override need not repeat 'virtual'
  function int f(int d);
    pkg::hits += d;
    return d;
  endfunction
  function int parent_f(int d);
    return super.f(d) * 0;
  endfunction
endclass

class Hot2 extends Base;
  function int f(int d);
    pkg::hits += 2 * d;
    return d;
  endfunction
endclass

// Only an override of a pure override has side effects
class Deep;
  virtual function int f(int d);
    return d;
  endfunction
endclass

class DeepMid extends Deep;
  function int f(int d);
    return d + 1;
  endfunction
endclass

class DeepHot extends DeepMid;
  function int f(int d);
    pkg::hits += d;
    return d;
  endfunction
endclass

virtual class Abs;
  pure virtual function int f(int d);
endclass

class AbsImpl extends Abs;
  extern virtual function int f(int d);
endclass

function int AbsImpl::f(int d);
  pkg::hits += d;
  return d;
endfunction

interface class Ifc;
  pure virtual function int f(int d);
endclass

interface class IfcDerived extends Ifc;
endclass

class IfcImpl implements IfcDerived;
  virtual function int f(int d);
    pkg::hits += d;
    return d;
  endfunction
endclass

class IfcPure implements Ifc;
  virtual function int f(int d);
    return d;
  endfunction
endclass

// The impure override of 'step' is reached only through the virtual call in 'Chain::run'
class Chain;
  virtual function int step(int d);
    return d;
  endfunction
  virtual function int run(int d);
    return step(d);
  endfunction
endclass

class ChainHot extends Chain;
  function int step(int d);
    pkg::hits += d;
    return d;
  endfunction
endclass

// Mutually recursive virtual methods with an impure override
class Ping;
  virtual function int ping(int d);
    return d == 0 ? 0 : pong(d - 1);
  endfunction
  virtual function int pong(int d);
    return d == 0 ? 0 : ping(d - 1);
  endfunction
endclass

class PingHot extends Ping;
  function int pong(int d);
    pkg::hits += 1;
    return d == 0 ? 0 : ping(d - 1);
  endfunction
endclass

// Overrides with side effects only through the virtual calls they make
class Outer;
  virtual function int run(int d);
    return d;
  endfunction
  virtual function int step(int d);
    return d;
  endfunction
endclass

class OuterMid extends Outer;
  function int run(int d);
    return step(d);
  endfunction
endclass

class OuterHot extends OuterMid;
  function int step(int d);
    pkg::hits += d;
    return d;
  endfunction
endclass

class Wrap;
  virtual function int run(int d);
    return d;
  endfunction
endclass

class WrapMid extends Wrap;
  function int run(int d);
    return helper(d);
  endfunction
  function int helper(int d);
    return step(d);
  endfunction
  virtual function int step(int d);
    return d;
  endfunction
endclass

class WrapHot extends WrapMid;
  function int step(int d);
    pkg::hits += d;
    return d;
  endfunction
endclass

// An override with side effects through randomize()
class Rand;
  rand int x;
  int draws;
  virtual function int f();
    return 0;
  endfunction
  function void post_randomize();
    ++draws;
  endfunction
endclass

class RandHot extends Rand;
  function int f();
    return this.randomize();
  endfunction
endclass

class Pure;
  virtual function int f(int d);
    return d + 1;
  endfunction
endclass

class PureDerived extends Pure;
  function int f(int d);
    return d + 2;
  endfunction
endclass

class Obj;
  function int read_value();
    return 3;
  endfunction
endclass

module t;
  int d;

  initial begin
    Base b;
    Hot h;
    int r;
    d = $urandom_range(3, 9);
    h = new;
    b = h;
    pkg::hits = 0;
    r = b.f(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = b.f(d) & 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = int'(b.f(d) == b.f(d));
    `checkd(r, 1);
    `checkd(pkg::hits, 2 * d);
    pkg::hits = 0;
    r = (b.f(d) != 0) ? 5 : 5;
    `checkd(r, 5);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = b.g(d);
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = b.g_this(d);
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    // 'super.f' runs only the base method
    pkg::hits = 0;
    r = h.parent_f(d);
    `checkd(r, 0);
    `checkd(pkg::hits, 0);
  end

  initial begin
    Deep b;
    DeepHot h;
    int r;
    h = new;
    b = h;
    #1;
    pkg::hits = 0;
    r = b.f(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
  end

  initial begin
    Abs a;
    AbsImpl ai;
    int r;
    ai = new;
    a = ai;
    #2;
    pkg::hits = 0;
    r = a.f(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
  end

  initial begin
    Ifc i;
    IfcDerived j;
    IfcImpl ii;
    IfcPure ip;
    int r;
    ii = new;
    ip = new;
    #3;
    i = ii;
    pkg::hits = 0;
    r = i.f(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    j = ii;
    pkg::hits = 0;
    r = j.f(d) & 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    i = ip;
    pkg::hits = 0;
    r = i.f(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, 0);
  end

  initial begin
    Chain c;
    ChainHot ch;
    Ping p;
    PingHot ph;
    int r;
    ch = new;
    c = ch;
    ph = new;
    p = ph;
    #4;
    pkg::hits = 0;
    r = c.run(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = p.ping(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, (d + 1) / 2);
  end

  initial begin
    Outer o;
    OuterHot oh;
    Wrap w;
    WrapHot wh;
    Rand ra;
    RandHot rh;
    int r;
    oh = new;
    o = oh;
    wh = new;
    w = wh;
    rh = new;
    ra = rh;
    #5;
    pkg::hits = 0;
    r = o.run(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    pkg::hits = 0;
    r = w.run(d) * 0;
    `checkd(r, 0);
    `checkd(pkg::hits, d);
    r = ra.f() * 0;
    `checkd(r, 0);
    `checkd(rh.draws, 1);
  end

  initial begin
    Pure p;
    PureDerived pd;
    int r;
    pd = new;
    p = pd;
    #6;
    r = p.f(d);
    `checkd(r, d + 2);
    r = p.f(d) * 0;
    `checkd(r, 0);
  end

  // The object a method is called on is evaluated too
  Obj o;
  int receiver_hits;
  function automatic Obj receiver();
    ++receiver_hits;
    return o;
  endfunction
  initial begin
    int r;
    o = new;
    #7;
    receiver_hits = 0;
    r = receiver().read_value() * 0;
    `checkd(r, 0);
    `checkd(receiver_hits, 1);
  end

  initial begin
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
