// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() of the object of a class handle in a rand unpacked struct that fails makes the
// randomize() of the object holding the struct fail, leaving the values its constraints solved
// as they were (IEEE 1800-2023 18.6.3)

class Obj;
  rand bit [3:0] x;
  bit bad;
  constraint c_x {
    bad -> x > 4'd15;  // Unsatisfiable when bad
  }
endclass

typedef struct {rand Obj h;} st_t;

class Holder;
  rand st_t s;
  rand bit [3:0] k;
  static rand bit [3:0] sk;
  rand bit [3:0] q[$];
  constraint c_k {
    k == 4'd7;
    sk == 4'd12;
    q.size() == 2;
    foreach (q[i]) q[i] == 4'd9;
  }
endclass

class BasicHolder;
  rand st_t s;
  rand bit [3:0] z;  // In no constraint
endclass

// The other rand members of a struct holding the handle, also of a struct in it, and the
// variables of an object a handle in it holds
class Okay;
  rand bit [3:0] y;
  constraint c_y {y inside {[1 : 5]};}
endclass

typedef struct {
  rand bit [3:0] b;
  rand Okay o;
} inner_t;

typedef struct {
  rand bit [3:0] a;
  rand Obj h;
  rand inner_t n;
} outer_t;

class StructHolder;
  rand outer_t s;
  rand bit [3:0] k;
  constraint c_k {k == 4'd7;}
endclass

// Of a derived class, randomized through a base class handle
class BaseHolder;
  rand bit [3:0] k;
  constraint c_k {k == 4'd7;}
endclass

class DerivedHolder extends BaseHolder;
  rand st_t s;
endclass

class ArrayHolder;
  rand st_t sa[2];
  rand bit [3:0] k;
  constraint c_k {k == 4'd5;}
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic ArrayHolder ah = new;
    automatic BasicHolder bh = new;
    int ok;
    h.s.h = new;
    h.s.h.bad = 1'b1;
    h.k = 4'd1;
    Holder::sk = 4'd3;
    h.q = '{4'd2};
    repeat (2) begin
      ok = h.randomize();
      `checkd(ok, 0);
      `checkd(h.k, 1);
      `checkd(Holder::sk, 3);
      `checkd(h.q.size(), 1);
      `checkd(h.q[0], 2);
    end
    h.s.h.bad = 1'b0;
    ok = h.randomize();
    `checkd(ok, 1);
    `checkd(h.k, 7);
    `checkd(Holder::sk, 12);
    `checkd(h.q.size(), 2);
    `checkd(h.q[1], 9);
    // Also of an inline randomize()
    h.s.h.bad = 1'b1;
    ok = h.randomize() with {k != 4'd0;};
    `checkd(ok, 0);
    `checkd(h.k, 7);
    `checkd(h.q.size(), 2);
    // Also of a member basic randomize() randomizes
    bh.s.h = new;
    bh.s.h.bad = 1'b1;
    bh.z = 4'd3;
    repeat (4) begin
      ok = bh.randomize();
      `checkd(ok, 0);
      `checkd(bh.z, 3);
    end
    ah.sa[0].h = new;
    ah.sa[1].h = new;
    ah.sa[1].h.bad = 1'b1;
    ah.k = 4'd1;
    ok = ah.randomize();
    `checkd(ok, 0);
    `checkd(ah.k, 1);
    ah.sa[1].h.bad = 1'b0;
    ok = ah.randomize();
    `checkd(ok, 1);
    `checkd(ah.k, 5);
    begin
      automatic StructHolder sh = new;
      sh.s.h = new;
      sh.s.n.o = new;
      sh.s.h.bad = 1'b1;
      sh.k = 4'd1;
      sh.s.a = 4'd2;
      sh.s.n.b = 4'd3;
      sh.s.n.o.y = 4'd12;
      repeat (4) begin
        ok = sh.randomize();
        `checkd(ok, 0);
        `checkd(sh.k, 1);
        `checkd(sh.s.a, 2);
        `checkd(sh.s.n.b, 3);
        `checkd(sh.s.n.o.y, 12);
      end
      sh.s.h.bad = 1'b0;
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(sh.k, 7);
      `checkd(sh.s.n.o.y inside {[1 : 5]}, 1'b1);
    end
    begin
      automatic DerivedHolder dh = new;
      automatic BaseHolder bh2 = dh;
      dh.s.h = new;
      dh.s.h.bad = 1'b1;
      dh.k = 4'd1;
      ok = bh2.randomize();
      `checkd(ok, 0);
      `checkd(dh.k, 1);
      ok = bh2.randomize() with {k != 4'd0;};
      `checkd(ok, 0);
      `checkd(dh.k, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
