// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The members of these objects have a rand_mode, which a constraint reading them through a
// handle checks, and which a null handle has not
class Obj;
  rand bit [6:0] x;
  constraint c_x {x < 7'd50;}
endclass

// A member read through a rand handle
class Direct;
  rand Obj o;
  rand bit [6:0] z;
  constraint c_o {
    o.x > 7'd3;
    z < 7'd9;
  }
endclass

// Read through an element of a rand array of handles
class Element;
  rand Obj es[2];
  constraint c_e {es[0].x > 7'd3;}
endclass

// Read through each element
class Each;
  rand Obj es[3];
  constraint c_each {foreach (es[i]) es[i].x > 7'd3;}
endclass

// Read through an element of a member object's array
class Holder;
  rand Obj es[1];
endclass
class Outer;
  rand Holder h;
  constraint c_h {h.es[0].x == 7'd42;}
  function new;
    h = new;
  endfunction
endclass

// Read through handles with a rand_mode too
class HObj;
  rand bit [3:0] x;
endclass
class HandleMode;
  rand HObj o;
  rand bit [3:0] k;
  constraint c_o {
    o.x == k;
    k == 4'd3;
  }
endclass
class OuterMode;
  rand HandleMode hm;
  rand bit [3:0] t;
  constraint c_hm {t == hm.o.x;}
endclass

// Read through a static handle with a rand_mode
class StaticMode;
  rand static HObj so;
  rand bit [3:0] k;
  constraint c_so {
    so.x == k;
    k == 4'd4;
  }
endclass

// Read through an element of a member object's array with its rand_mode off, by a state index
class NObj;
  rand bit [5:0] x;
endclass
class NArr;
  rand NObj arr[2];
  function new;
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass
class NHolder;
  rand NArr m;
  rand bit [5:0] y;
  bit enabled;
  int idx;
  constraint c_n {
    if (enabled) y == m.arr[idx].x;
    else y == 6'd18;
  }
  function new;
    m = new;
  endfunction
endclass

// A guard whose random variables have their rand_mode() off is a state guard (IEEE 1800-2023
// 18.8), keeping a read through a null handle out where false (18.5.12)
class GObj;
  rand bit [6:0] x;
endclass
class Guarded;
  rand GObj o;
  rand GObj g;
  rand bit en;
  rand bit other;
  rand bit [3:0] a;
  rand bit [3:0] b;
  rand bit [6:0] y;
  constraint c_g {
    if (en) y == o.x;
    else y == 7'd5;
    (en && other) -> y == o.x;
    (a + b == 4'd7) -> y == o.x;
    g.x[0] -> y == o.x;
  }
endclass

// A guard of a member of an object takes the rand_mode() of the member in that object, not that
// of a variable of the object holding it
class ModeSlot;
  rand bit first;
  rand GObj g;
  rand bit [6:0] y;
  bit flip[2];
  constraint c_m {
    if (g.x[0] ^ flip[1]) y == 7'd1;
    else y == 7'd0;
  }
endclass

// A guard calling a function calls it as often while its variables are random as while their
// rand_mode() is off
class Getter;
  int calls;
  function bit get_bit(int i);
    ++calls;
    return i[0];
  endfunction
endclass
class CallGuard;
  rand bit en;
  rand bit [6:0] y;
  Getter gt;
  constraint c_c {
    if (en == gt.get_bit(1)) y == 7'd3;
    else y == 7'd4;
  }
endclass

// A guard of a variable whose rand_mode() is off and of an element of a rand array read through
// another handle to an object being solved takes the element's solved value
class ArrLeaf;
  rand bit arr[2];
endclass
class SelAlias;
  rand ArrLeaf h;
  ArrLeaf mirror;
  rand bit held;
  rand bit y;
  constraint c_s {
    h.arr[1] == 1'b1;
    if (held ^ mirror.arr[1]) y == 1'b1;
    else y == 1'b0;
  }
endclass

// A guard of a variable whose rand_mode() is off and of an element of a state array is a state
// guard, keeping a read through a null handle out where false
class SelState;
  rand bit held;
  rand GObj missing;
  rand bit [6:0] y;
  bit flip[2];
  constraint c_t {
    if (held ^ flip[1]) y == missing.x;
    else y == 7'd0;
  }
endclass

// A guard of a variable whose rand_mode() is off and of a rand member read through another
// handle to an object being solved takes the member's solved value
class Leaf;
  rand bit x;
endclass
class AliasGuard;
  rand Leaf h;
  Leaf mirror;
  rand bit held;
  rand bit y;
  constraint c_a {
    h.x == 1'b1;
    if (held ^ mirror.x) y == 1'b1;
    else y == 1'b0;
  }
endclass

module t;
  initial begin
    automatic Obj other = new;
    automatic Direct d = new;
    automatic Element e = new;
    automatic Each each = new;
    automatic Outer outer = new;
    int ok;
    // Gives the members of Obj a rand_mode
    other.x.rand_mode(0);

    ok = d.randomize();
    `checkd(ok, 0);
    d.o = new;
    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(d.o.x > 7'd3 && d.o.x < 7'd50 && d.z < 7'd9, 1'b1);

    ok = e.randomize();
    `checkd(ok, 0);
    e.es[0] = new;
    e.es[1] = new;
    ok = e.randomize();
    `checkd(ok, 1);
    `checkd(e.es[0].x > 7'd3 && e.es[0].x < 7'd50, 1'b1);

    each.es[0] = new;
    each.es[1] = new;
    ok = each.randomize();
    `checkd(ok, 0);
    each.es[2] = new;
    ok = each.randomize();
    `checkd(ok, 1);
    foreach (each.es[i]) `checkd(each.es[i].x > 7'd3 && each.es[i].x < 7'd50, 1'b1);
    each.es[1].x.rand_mode(0);
    each.es[1].x = 7'd20;
    ok = each.randomize();
    `checkd(ok, 1);
    `checkd(each.es[1].x, 7'd20);

    ok = outer.randomize();
    `checkd(ok, 0);
    outer.h.es[0] = new;
    ok = outer.randomize();
    `checkd(ok, 1);
    `checkd(outer.h.es[0].x, 7'd42);
    outer.h.es[0].x.rand_mode(0);
    outer.h.es[0].x = 7'd42;
    ok = outer.randomize();
    `checkd(ok, 1);

    begin
      automatic HObj dummy = new;
      automatic HandleMode hm = new;
      automatic HandleMode hm2 = new;
      automatic OuterMode om = new;
      automatic OuterMode om2 = new;
      // Gives the members of HObj, the handle of HandleMode and that of OuterMode a rand_mode
      dummy.x.rand_mode(0);
      hm2.o = new;
      hm2.o.rand_mode(1);
      om2.hm = new;
      om2.hm.rand_mode(1);
      ok = hm.randomize();
      `checkd(ok, 0);
      hm.o = new;
      ok = hm.randomize();
      `checkd(ok, 1);
      `checkd(hm.o.x, 4'd3);
      om.hm = new;
      ok = om.randomize();
      `checkd(ok, 0);
      om.hm.o = new;
      ok = om.randomize();
      `checkd(ok, 1);
      `checkd(om.t, om.hm.o.x);
    end
    begin
      automatic StaticMode sm = new;
      sm.so = new;
      sm.so.rand_mode(1);
      StaticMode::so = null;
      ok = sm.randomize();
      `checkd(ok, 0);
      StaticMode::so = new;
      ok = sm.randomize();
      `checkd(ok, 1);
      `checkd(StaticMode::so.x, 4'd4);
    end

    begin
      automatic NHolder nh = new;
      automatic NObj keep;
      nh.m.arr.rand_mode(0);
      nh.m.arr[0].x.rand_mode(0);
      nh.m.arr[0].x = 6'd27;
      nh.idx = 0;
      nh.enabled = 1'b1;
      ok = nh.randomize();
      `checkd(ok, 1);
      `checkd(nh.y, 6'd27);
      keep = nh.m.arr[0];
      nh.m.arr[0] = null;
      nh.enabled = 1'b0;
      ok = nh.randomize();
      `checkd(ok, 1);
      `checkd(nh.y, 6'd18);
      nh.enabled = 1'b1;
      ok = nh.randomize();
      `checkd(ok, 0);
      nh.m.arr[0] = keep;
      ok = nh.randomize();
      `checkd(ok, 1);
      `checkd(nh.y, 6'd27);
    end

    begin
      automatic Guarded gd = new;
      gd.g = new;
      gd.en = 1'b0;
      gd.a = 4'd1;
      gd.b = 4'd2;
      gd.g.x = 7'd6;
      gd.en.rand_mode(0);
      gd.a.rand_mode(0);
      gd.b.rand_mode(0);
      gd.g.x.rand_mode(0);
      repeat (5) begin
        ok = gd.randomize();
        `checkd(ok, 1);
        `checkd(gd.y, 7'd5);
      end
      // The read is evaluated through a true state guard
      gd.b = 4'd6;
      ok = gd.randomize();
      `checkd(ok, 0);
      gd.b = 4'd2;
      gd.g.x = 7'd7;
      ok = gd.randomize();
      `checkd(ok, 0);
      gd.g.x = 7'd6;
      gd.en = 1'b1;
      ok = gd.randomize();
      `checkd(ok, 0);
      // A random guard may hold
      gd.en = 1'b0;
      gd.en.rand_mode(1);
      ok = gd.randomize();
      `checkd(ok, 0);
    end
    begin
      automatic AliasGuard ag = new;
      ag.h = new;
      ag.mirror = ag.h;
      ag.held = 1'b0;
      ag.held.rand_mode(0);
      repeat (5) begin
        ag.h.x = 1'b0;
        ok = ag.randomize();
        `checkd(ok, 1);
        `checkd(ag.h.x, 1'b1);
        `checkd(ag.y, 1'b1);
      end
    end
    begin
      automatic SelAlias sa = new;
      automatic SelState st = new;
      sa.h = new;
      sa.mirror = sa.h;
      sa.held = 1'b0;
      sa.held.rand_mode(0);
      repeat (5) begin
        sa.h.arr[1] = 1'b0;
        ok = sa.randomize();
        `checkd(ok, 1);
        `checkd(sa.h.arr[1], 1'b1);
        `checkd(sa.y, 1'b1);
      end
      st.flip[1] = 1'b1;
      st.held = 1'b1;
      st.held.rand_mode(0);
      ok = st.randomize();
      `checkd(ok, 1);
      `checkd(st.y, 7'd0);
    end
    begin
      automatic ModeSlot ms = new;
      ms.g = new;
      ms.flip[1] = 1'b1;
      ms.first.rand_mode(0);
      repeat (10) begin
        ok = ms.randomize();
        `checkd(ok, 1);
        `checkd(ms.y, 7'(ms.g.x[0] ^ ms.flip[1]));
      end
    end
    begin
      automatic CallGuard cg = new;
      int active_calls;
      cg.gt = new;
      ok = cg.randomize();
      `checkd(ok, 1);
      active_calls = cg.gt.calls;
      cg.gt.calls = 0;
      cg.en = 1'b0;
      cg.en.rand_mode(0);
      ok = cg.randomize();
      `checkd(ok, 1);
      `checkd(cg.y, 7'd4);
      `checkd(active_calls, cg.gt.calls);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
