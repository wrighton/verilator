// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of rand class handles held in rand members of rand unpacked structs are
// randomized with their container (IEEE 1800-2023 18.4), also when their class is not
// randomized anywhere else: no randomize() of C below but through the structs

// The constraints of a member object of such an object are solved with it
class E;
  rand bit [3:0] e;
  constraint c_e {e inside {[2 : 5]};}
endclass

class C;
  rand bit [3:0] c;
  rand E ee;
  int pre_count;
  int post_count;
  constraint c_c {
    c[0] == 1'b1;
    ee.e != 4'd3;
  }
  function new();
    ee = new;
  endfunction
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class CD extends C;
  constraint c_d {c > 4'd8;}
endclass

typedef struct {
  rand C h;
  rand bit [3:0] k;
  C plain;  // Not rand, not randomized
} S;

typedef struct {
  rand S inner;
  rand C arr[2];
} N;

// Through a member object
class M;
  rand S s;
  function new();
    s.h = new;
  endfunction
endclass

class H;
  rand S s;
  rand S sa[2];
  rand N n;
  S nr;  // Not rand, not randomized
  rand S nul;  // A null handle, which has nothing to randomize
  rand M m;
  function new();
    CD cd;
    s.h = new;
    s.plain = new;
    foreach (sa[i]) sa[i].h = new;
    cd = new;
    sa[1].h = cd;
    n.inner.h = new;
    foreach (n.arr[i]) n.arr[i] = new;
    nr.h = new;
    m = new;
  endfunction
endclass

// A class of such handles also of a rand member, whose constraints the container solves
class C2;
  rand bit [3:0] c;
  rand E ee;
  int pre_count;
  int post_count;
  constraint c_c {
    c[0] == 1'b1;
    ee.e != 4'd3;
  }
  function new();
    ee = new;
  endfunction
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

typedef struct {rand C2 h;} S2;

class HD;
  rand S2 s;
  rand C2 d;
  constraint c_hd {d.c < 4'd8;}
  function new();
    s.h = new;
    d = new;
  endfunction
endclass

// Structs whose other members the container solves, as it constrains them: the objects of their
// handles are still randomized by their own randomize()
class HC;
  rand S s;
  rand S sa[2];
  rand N n;
  rand S nul;
  constraint c_k {
    s.k == 4'd3;
    foreach (sa[i]) sa[i].k == 4'(i + 1);
    n.inner.k == 4'd7;
    nul.k == 4'd5;
  }
  function new();
    s.h = new;
    foreach (sa[i]) sa[i].h = new;
    n.inner.h = new;
    foreach (n.arr[i]) n.arr[i] = new;
  endfunction
endclass

// A failing solve keeps the struct members it constrains
class HF;
  rand S s;
  constraint c_k {
    s.k == 4'd1;
    s.k == 4'd2;
  }
  function new();
    s.h = new;
  endfunction
endclass

// An object of a handle in a struct whose own randomize() fails fails randomize(), after the
// values of the object holding the struct are solved, which are assigned back (18.6.3)
class Bad;
  rand bit [6:0] x;
  constraint c_bad {
    x == 7'd17;
    x == 7'd18;
  }
endclass

typedef struct {
  rand Bad h;
  rand bit [3:0] k;
} SB;

typedef struct {rand Bad h;} SB2;

class HB;
  rand SB s;
  constraint c_k {s.k == 4'd3;}
  function new();
    s.h = new;
  endfunction
endclass

class HB2;
  rand SB2 s;
  rand bit [3:0] y;
  constraint c_y {y == 4'd3;}
  function new();
    s.h = new;
  endfunction
endclass

// With the rand_mode() of a struct off, the objects of its handles are not randomized (IEEE
// 1800-2023 18.8), also where the container solves the struct's other members
class HM;
  rand S s;
  rand S sa[2];
  rand N n;
  rand bit [6:0] z;
  constraint c_z {z > 7'd3;}
  function new();
    s.h = new;
    foreach (sa[i]) sa[i].h = new;
    n.inner.h = new;
    foreach (n.arr[i]) n.arr[i] = new;
  endfunction
endclass

class HMK;
  rand S s;
  constraint c_k {s.k == 4'd3;}
  function new();
    s.h = new;
  endfunction
endclass

// One object of a class of a cycle of rand handles, reached through the handle of a struct whose
// rand_mode() is off and through an array of handles in a struct whose rand_mode() is on, is
// randomized through the latter, its callbacks called once
class CY;
  rand bit [6:0] x;
  rand CY nxt;
  int pre_count;
  int post_count;
  constraint c_x {x < 7'd20;}
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

typedef struct {rand CY h;} SY;
typedef struct {rand CY a[2];} AY;

class HY;
  rand SY off_s;
  rand AY on_s;
endclass

module t;
  task automatic check(C c, int calls);
    `checkd(c.pre_count, calls);
    `checkd(c.post_count, calls);
    `checkd(c.c[0], 1'b1);
    `checkd(c.ee.e inside {[2 : 5]}, 1'b1);
    `checkd(c.ee.e != 4'd3, 1'b1);
  endtask

  initial begin
    automatic H h = new;
    automatic HD hd = new;
    automatic HC hc = new;
    automatic HF hf = new;
    automatic int ok;
    automatic bit seen[bit [3:0]];
    for (int call = 1; call <= 20; ++call) begin
      ok = h.randomize();
      `checkd(ok, 1);
      check(h.s.h, call);
      check(h.sa[0].h, call);
      check(h.sa[1].h, call);
      `checkd(h.sa[1].h.c > 4'd8, 1'b1);
      check(h.n.inner.h, call);
      check(h.n.arr[0], call);
      check(h.n.arr[1], call);
      `checkd(h.nul.h, null);
      check(h.m.s.h, call);
      seen[h.s.h.c] = 1'b1;
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.s.h.pre_count, call);
      `checkd(hd.s.h.post_count, call);
      `checkd(hd.s.h.c[0], 1'b1);
      `checkd(hd.s.h.ee.e inside {[2 : 5]}, 1'b1);
      `checkd(hd.s.h.ee.e != 4'd3, 1'b1);
      `checkd(hd.d.c < 4'd8, 1'b1);
      `checkd(hd.d.ee.e inside {[2 : 5]}, 1'b1);
      ok = hc.randomize();
      `checkd(ok, 1);
      `checkd(hc.s.k, 4'd3);
      check(hc.s.h, call);
      `checkd(hc.sa[0].k, 4'd1);
      `checkd(hc.sa[1].k, 4'd2);
      check(hc.sa[0].h, call);
      check(hc.sa[1].h, call);
      `checkd(hc.n.inner.k, 4'd7);
      check(hc.n.inner.h, call);
      check(hc.n.arr[0], call);
      check(hc.n.arr[1], call);
      `checkd(hc.nul.k, 4'd5);
      `checkd(hc.nul.h, null);
    end
    hf.s.k = 4'd9;
    ok = hf.randomize();
    `checkd(ok, 0);
    `checkd(hf.s.k, 4'd9);
    begin
      automatic HB hb = new;
      automatic HB2 hb2 = new;
      hb.s.k = 4'd9;
      hb.s.h.x = 7'd99;
      ok = hb.randomize();
      `checkd(ok, 0);
      `checkd(hb.s.h.x, 7'd99);
      `checkd(hb.s.k, 4'd9);
      hb2.y = 4'd9;
      hb2.s.h.x = 7'd99;
      ok = hb2.randomize();
      `checkd(ok, 0);
      `checkd(hb2.s.h.x, 7'd99);
      `checkd(hb2.y, 4'd9);
    end
    begin
      automatic HM hm = new;
      automatic HMK hmk = new;
      hm.s.rand_mode(0);
      hm.sa.rand_mode(0);
      hm.n.rand_mode(0);
      hmk.s.k = 4'd3;
      hmk.s.rand_mode(0);
      repeat (10) begin
        hm.s.h.c = 4'd6;
        hm.sa[1].h.c = 4'd6;
        hm.n.inner.h.c = 4'd6;
        hm.n.arr[1].c = 4'd6;
        hmk.s.h.c = 4'd6;
        ok = hm.randomize();
        `checkd(ok, 1);
        `checkd(hm.z > 7'd3, 1'b1);
        `checkd(hm.s.h.c, 4'd6);
        `checkd(hm.sa[1].h.c, 4'd6);
        `checkd(hm.n.inner.h.c, 4'd6);
        `checkd(hm.n.arr[1].c, 4'd6);
        ok = hmk.randomize();
        `checkd(ok, 1);
        `checkd(hmk.s.h.c, 4'd6);
      end
      `checkd(hm.s.h.post_count, 0);
      `checkd(hm.sa[1].h.post_count, 0);
      `checkd(hm.n.arr[1].post_count, 0);
      `checkd(hmk.s.h.post_count, 0);
      hm.s.rand_mode(1);
      hm.sa.rand_mode(1);
      hm.n.rand_mode(1);
      ok = hm.randomize();
      `checkd(ok, 1);
      check(hm.s.h, 1);
      check(hm.sa[1].h, 1);
      check(hm.n.inner.h, 1);
      check(hm.n.arr[1], 1);
      hmk.s.rand_mode(1);
      ok = hmk.randomize();
      `checkd(ok, 1);
      check(hmk.s.h, 1);
      hm.rand_mode(0);
      hm.z = 7'd5;
      hm.s.h.c = 4'd6;
      ok = hm.randomize();
      `checkd(ok, 1);
      `checkd(hm.z, 7'd5);
      `checkd(hm.s.h.c, 4'd6);
      `checkd(hm.s.h.post_count, 1);
    end
    begin
      automatic HY hy = new;
      automatic CY cy = new;
      hy.off_s.h = cy;
      hy.on_s.a[0] = cy;
      hy.off_s.rand_mode(0);
      cy.x = 7'd99;
      ok = hy.randomize();
      `checkd(ok, 1);
      `checkd(cy.x < 7'd20, 1'b1);
      `checkd(cy.pre_count, 1);
      `checkd(cy.post_count, 1);
    end
    `checkd(seen.size() > 1, 1'b1);
    `checkd(h.s.plain.pre_count, 0);
    `checkd(h.nr.h.pre_count, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
