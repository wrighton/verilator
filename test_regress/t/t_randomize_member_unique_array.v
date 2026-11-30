// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A unique constraint with arrays makes their elements and its other members all distinct
// (IEEE 1800-2023 18.5.4): in the class's own randomize(), through a rand handle to an object
// of it, where the object of a null handle is not randomized (18.4), with a member whose
// rand_mode is off, which is state (18.8), and in a constraint of the holder itself.

class Arr;
  rand bit [1:0] a[4];
  constraint c_u {unique {a};}
endclass

class Que;
  rand bit [2:0] q[$];
  constraint c_u {unique {q};}
endclass

class Mixed;
  rand bit [2:0] p, r;
  rand bit [2:0] a[3];
  constraint c_u {unique {p, a, r};}
endclass

class MixedDyn;
  rand bit [3:0] p;
  rand bit [3:0] d[];
  int n = 3;
  constraint c_s {d.size() == n;}
  constraint c_u {unique {p, d};}
endclass

// An array before a variable
class ArrFirst;
  rand bit [3:0] q[3];
  rand bit [3:0] x;
  constraint c_u {unique {q, x};}
endclass

class Holder;
  rand Arr arr;
  rand Que que;
  rand Mixed mixed;
  rand int x;
  constraint c_x {x inside {[0 : 9]};}
endclass

class Outer;
  rand Holder holder;
endclass

class Elems;
  rand bit [3:0] p;
  rand bit [3:0] a[3];
endclass

class Pair;
  rand bit [2:0] a[2];
endclass

// A unique constraint of the holder itself with arrays of member objects, which reads them
// through the handles: through a null handle as an evaluation error (18.5.12)
class Own;
  rand bit [2:0] w;
  rand Pair u1, u2;
  constraint c_u {unique {w, u1.a, u2.a};}
endclass

module t;
  function automatic bit arrOk(Arr o);
    foreach (o.a[i]) foreach (o.a[j]) if (i < j && o.a[i] == o.a[j]) return 0;
    return 1;
  endfunction
  function automatic bit queOk(Que o);
    foreach (o.q[i]) foreach (o.q[j]) if (i < j && o.q[i] == o.q[j]) return 0;
    return 1;
  endfunction
  function automatic bit mixedOk(Mixed o);
    if (o.p == o.r) return 0;
    foreach (o.a[i]) begin
      if (o.a[i] == o.p || o.a[i] == o.r) return 0;
      foreach (o.a[j]) if (i < j && o.a[i] == o.a[j]) return 0;
    end
    return 1;
  endfunction
  function automatic bit mixedDynOk(MixedDyn o);
    if (o.d.size() != o.n) return 0;
    foreach (o.d[i]) begin
      if (o.d[i] == o.p) return 0;
      foreach (o.d[j]) if (i < j && o.d[i] == o.d[j]) return 0;
    end
    return 1;
  endfunction

  initial begin
    Holder h;
    Outer o;
    Mixed m;
    MixedDyn md;
    ArrFirst af;
    Elems e;
    Own own;
    int ok;
    // Through null handles
    h = new;
    repeat (8) begin
      ok = h.randomize();
      `checkd(ok, 1);
    end
    // Through non-null handles
    h.arr = new;
    h.que = new;
    h.que.q = '{0, 0, 0, 0, 0};
    h.mixed = new;
    repeat (16) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(arrOk(h.arr), 1);
      `checkd(h.que.q.size(), 5);
      `checkd(queOk(h.que), 1);
      `checkd(mixedOk(h.mixed), 1);
    end
    // Two handles down, null then not
    o = new;
    o.holder = new;
    repeat (4) begin
      ok = o.randomize();
      `checkd(ok, 1);
    end
    o.holder.mixed = new;
    repeat (16) begin
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(mixedOk(o.holder.mixed), 1);
    end
    // Randomized alone
    m = new;
    md = new;
    repeat (16) begin
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(mixedOk(m), 1);
      ok = md.randomize();
      `checkd(ok, 1);
      `checkd(mixedDynOk(md), 1);
    end
    // An array before a variable
    af = new;
    repeat (16) begin
      ok = af.randomize();
      `checkd(ok, 1);
      foreach (af.q[i]) begin
        `checkd(af.q[i] != af.x, 1);
        foreach (af.q[j]) if (i < j) `checkd(af.q[i] != af.q[j], 1);
      end
    end
    // Of one element and a variable
    md.n = 1;
    repeat (16) begin
      ok = md.randomize();
      `checkd(ok, 1);
      `checkd(mixedDynOk(md), 1);
    end
    // A member whose rand_mode is off
    m.p = 3'd5;
    m.p.rand_mode(0);
    repeat (16) begin
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(m.p, 5);
      `checkd(mixedOk(m), 1);
    end
    // The holder's own unique constraint, through a null handle then not
    own = new;
    own.u1 = new;
    ok = own.randomize();
    `checkd(ok, 0);
    own.u2 = new;
    repeat (16) begin
      ok = own.randomize();
      `checkd(ok, 1);
      foreach (own.u1.a[i]) begin
        `checkd(own.u1.a[i] != own.w && own.u2.a[i] != own.w, 1);
        foreach (own.u2.a[j]) `checkd(own.u1.a[i] != own.u2.a[j], 1);
      end
      `checkd(own.u1.a[0] != own.u1.a[1] && own.u2.a[0] != own.u2.a[1], 1);
    end
    // Inline
    e = new;
    repeat (16) begin
      ok = e.randomize() with {unique {p, a};};
      `checkd(ok, 1);
      foreach (e.a[i]) begin
        `checkd(e.a[i] != e.p, 1);
        foreach (e.a[j]) if (i < j) `checkd(e.a[i] != e.a[j], 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
