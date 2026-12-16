// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function that updates an object through a class handle (an argument or a local) or a
// variable of another module has a side effect, as does a call that may dispatch to such an
// override, or whose receiver has one, so these calls are evaluated even where the result
// does not matter (IEEE 1800-2023 11.3.5)

class Ctr;
  int n;
  int arr[4];
endclass

class Base;
  virtual function int visit(Ctr c, int v);
    return v;
  endfunction
  // Pure, so calls may be folded
  function int plain(int v);
    return v + 1;
  endfunction
endclass

class Mid extends Base;
endclass

class Over extends Mid;
  virtual function int visit(Ctr c, int v);
    c.n++;
    return v;
  endfunction
endclass

// All overrides pure, so calls may be folded
class PBase;
  virtual function int pv(int v);
    return v;
  endfunction
endclass

class POver extends PBase;
  virtual function int pv(int v);
    return v * 2;
  endfunction
endclass

virtual class Abs;
  pure virtual function int av(Ctr c, int v);
endclass

class Impl extends Abs;
  virtual function int av(Ctr c, int v);
    c.n++;
    return v;
  endfunction
endclass

interface class Ifc;
  pure virtual function int iv(Ctr c, int v);
endclass

class IImpl implements Ifc;
  virtual function int iv(Ctr c, int v);
    c.n++;
    return v;
  endfunction
endclass

// An override of an override with a side effect
class Top;
  virtual function int tv(Ctr c, int v);
    return v;
  endfunction
endclass

class Mid2 extends Top;
  virtual function int tv(Ctr c, int v);
    return v + 1;
  endfunction
endclass

class Leaf extends Mid2;
  virtual function int tv(Ctr c, int v);
    c.n++;
    return v;
  endfunction
endclass

// Only an override in a class not deriving from the static class of the object called on has
// a side effect, so calls through that class may be folded
class Root2;
  virtual function int rv(int v);
    return v;
  endfunction
endclass

class PureSub extends Root2;
endclass

class ImpureSib extends Root2;
  int n;
  virtual function int rv(int v);
    n++;
    return v;
  endfunction
endclass

// Two virtual methods calling each other through the object, declared in either order
class CycBase;
  virtual function int a(CycBase self, Ctr c, int depth);
    return 11;
  endfunction
  virtual function int b(CycBase self, Ctr c, int depth);
    return 13;
  endfunction
endclass

class CycAB extends CycBase;
  virtual function int a(CycBase self, Ctr c, int depth);
    int r;
    if (depth > 0) r = self.b(self, c, depth - 1);
    else r = 19;
    c.n++;
    return r;
  endfunction
  virtual function int b(CycBase self, Ctr c, int depth);
    if (depth > 0) return self.a(self, c, depth - 1);
    return 17;
  endfunction
endclass

class CycBA extends CycBase;
  virtual function int b(CycBase self, Ctr c, int depth);
    if (depth > 0) return self.a(self, c, depth - 1);
    return 17;
  endfunction
  virtual function int a(CycBase self, Ctr c, int depth);
    int r;
    if (depth > 0) r = self.b(self, c, depth - 1);
    else r = 19;
    c.n++;
    return r;
  endfunction
endclass

// An event control guarded by a virtual method with a side effect, accepted as before
class EvBase;
  event e;
  virtual function bit send();
    return 0;
  endfunction
endclass

class Sender extends EvBase;
  int hits;
  bit armed;
  function bit send();
    if (armed && hits == 0) hits++;
    return 0;
  endfunction
endclass

class Rcv;
  int v;
  function int read_value();
    return v;
  endfunction
endclass

module sub;
  int cnt;
endmodule

module t;
  sub u ();
  Ctr h;
  Base p;
  Over o;
  PBase pb;
  POver po;
  Abs ab;
  Impl im;
  Ifc ic;
  IImpl ii;
  Top tp;
  Leaf lf;
  Root2 r2;
  PureSub ps;
  ImpureSib is;
  CycBase cb;
  CycAB cab;
  CycBA cba;
  Ctr cab_c;
  Ctr cba_c;
  EvBase eb;
  Sender sn;
  bit awakened;
  bit [3:0][7:0] pk;
  Rcv rv;
  int rcnt;
  int r;
  int x;
  int b;
  logic [7:0] y;
  logic [7:0] a;

  function automatic int fc(Ctr c, input int v);
    c.n++;
    return v;
  endfunction

  function automatic logic [7:0] fc8(Ctr c, input logic [7:0] v);
    c.n++;
    return v;
  endfunction

  function automatic int fa(Ctr c, input int v);
    c.arr[1]++;
    return v;
  endfunction

  function automatic int fl(input int v);
    Ctr c;
    c = h;
    c.n++;
    return v;
  endfunction

  function automatic int fn(Ctr c, input int v);
    return fc(c, v);
  endfunction

  function automatic int fx(input int v);
    u.cnt++;
    return v;
  endfunction

  function automatic Rcv receiver();
    rcnt++;
    return rv;
  endfunction

  task automatic check(string what, int got, int exp);
    if (got != exp) $fatal(1, "%s: got %0d exp %0d", what, got, exp);
  endtask

  initial begin
    h = new;
    o = new;
    p = o;
    po = new;
    pb = po;
    im = new;
    ab = im;
    ii = new;
    ic = ii;
    lf = new;
    tp = lf;
    ps = new;
    is = new;
    r2 = is;
    rv = new;
    x = 5;
    a = 8'ha5;
    b = 0;
    r = fc(h, x) * 0;
    check("mul0", h.n, 1);
    r = fc(h, x) & 0;
    check("and0", h.n, 2);
    r = (fc(h, x) == fc(h, x)) ? 1 : 0;
    check("eq r", r, 1);
    check("eq", h.n, 4);
    r = fc(h, x) - fc(h, x);
    check("sub", h.n, 6);
    r = (fc(h, x) != 0) ? 7 : 7;
    check("cond", h.n, 7);
    r = 32'((fc(h, x) != 0) && 0);
    check("land", h.n, 8);
    r = 32'(0 && (fc(h, x) != 0));
    check("land short", h.n, 8);
    r = (b != 0) ? fc(h, x) : 3;
    check("cond arm", h.n, 8);
    y = 8'(((16'(fc8(h, a)) << 8) | 16'(x)) & 16'h00ff);
    check("masked or y", 32'(y), 5);
    check("masked or", h.n, 9);
    r = fn(h, x) * 0;
    check("nested", h.n, 10);
    r = fl(x) * 0;
    check("local", h.n, 11);
    r = fa(h, x) * 0;
    check("element", h.arr[1], 1);
    r = fx(x) * 0;
    check("xref", u.cnt, 1);
    r = p.visit(h, x) * 0;
    check("virtual", h.n, 12);
    r = ab.av(h, x) & 0;
    check("pure virtual", h.n, 13);
    r = ic.iv(h, x) * 0;
    check("interface class", h.n, 14);
    r = tp.tv(h, x) * 0;
    check("override of override", h.n, 15);
    r = r2.rv(x) * 0;
    check("sibling", is.n, 1);
    pk = 32'hc5a7913b;
    r = int'(pk[p.visit(h, x)*0]);
    check("packed index r", r, 32'h3b);
    check("packed index", h.n, 16);
    cab_c = new;
    cab = new;
    cb = cab;
    r = cb.a(cb, cab_c, 0) & 0;
    check("cycle ab a", cab_c.n, 1);
    r = cb.b(cb, cab_c, 1) & 0;
    check("cycle ab b", cab_c.n, 2);
    cba_c = new;
    cba = new;
    cb = cba;
    r = cb.a(cb, cba_c, 0) & 0;
    check("cycle ba a", cba_c.n, 1);
    r = cb.b(cb, cba_c, 1) & 0;
    check("cycle ba b", cba_c.n, 2);
    r = receiver().read_value() * 0;
    check("receiver", rcnt, 1);
    // Pure calls, folded away (the .py checks they are not emitted)
    r = p.plain(x) * 0;
    check("pure", r, 0);
    r = pb.pv(x) * 0;
    check("pure virtual overrides", r, 0);
    r = ps.rv(x) * 0;
    check("pure through subclass", r, 0);
    sn = new;
    eb = sn;
    fork
      begin
        // verilator lint_off SIDEEFFECT
        @(eb.e iff eb.send());
        // verilator lint_on SIDEEFFECT
        awakened = 1;
      end
    join_none
    #5;
    check("iff before", sn.hits, 0);
    sn.armed = 1;
    ->eb.e;
    #1;
    check("iff", sn.hits, 1);
    check("iff awakened", 32'(awakened), 0);
    $info("PASSED");
  end
endmodule
