// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading a member through a class handle in a rand unpacked struct is not
// solved with the object holding the struct yet, so randomize() fails with a warning naming
// the read, leaving every variable unchanged (IEEE 1800-2023 18.6.3); once solved, each call
// here returns 1.

class Obj;
  rand bit [3:0] x;
endclass

typedef struct {
  rand Obj h;
  rand bit [3:0] y;
} st_t;
typedef struct {rand st_t in;} nest_t;

class Holder;
  rand st_t s;
  rand bit [3:0] k;
  constraint c_s {
    s.h.x == k;
    k == 4'd7;
  }
endclass

class GateHolder;
  rand st_t s;
  rand bit [3:0] k;
  bit gate;
  constraint c_s {
    k == 4'd7;
    if (gate) s.h.x == k;
  }
endclass

class SoftGateHolder;
  rand st_t s;
  rand bit [3:0] k;
  bit gate;
  constraint c_s {
    k == 4'd7;
    if (gate) soft s.h.x == k;
  }
endclass

class ArrayHolder;
  rand st_t sa[2];
  constraint c_sa {sa[1].h.x > 4'd2;}
endclass

class EachHolder;
  rand st_t sa[2];
  constraint c_sa {foreach (sa[i]) sa[i].h.x > 4'd2;}
endclass

class NestHolder;
  rand nest_t n;
  constraint c_n {n.in.h.x < 4'd9;}
endclass

module t;
  initial begin
    automatic Obj dummy = new;
    automatic Holder hn = new;
    automatic Holder hs = new;
    automatic GateHolder gh = new;
    automatic SoftGateHolder sh = new;
    automatic ArrayHolder ah = new;
    automatic EachHolder eh = new;
    automatic NestHolder nh = new;
    Obj objp;
    int ok;
    hn.k = 4'd3;
    hn.s.y = 4'd4;
    ok = hn.randomize();
    `checkd(ok, 0);
    `checkd(hn.k, 3);
    `checkd(hn.s.y, 4);
    `checkd(hn.s.h == null, 1);
    hs.k = 4'd3;
    hs.s.y = 4'd4;
    hs.s.h = new;
    hs.s.h.x = 4'd5;
    objp = hs.s.h;
    repeat (2) begin
      ok = hs.randomize();
      `checkd(ok, 0);
      `checkd(hs.k, 3);
      `checkd(hs.s.y, 4);
      `checkd(hs.s.h == objp, 1);
      `checkd(hs.s.h.x, 5);
    end
    // With a rand_mode of the members of the object too
    dummy.x.rand_mode(0);
    ok = hs.randomize();
    `checkd(ok, 0);
    `checkd(hs.k, 3);
    `checkd(hs.s.h.x, 5);
    gh.s.h = new;
    gh.s.h.x = 4'd5;
    sh.s.h = new;
    sh.s.h.x = 4'd5;
    repeat (2) begin
      gh.gate = 1'b0;
      ok = gh.randomize();
      `checkd(ok, 0);
      `checkd(gh.k, 0);
      `checkd(gh.s.h.x, 5);
      gh.gate = 1'b1;
      ok = gh.randomize();
      `checkd(ok, 0);
      `checkd(gh.k, 0);
      `checkd(gh.s.h.x, 5);
      sh.gate = 1'b0;
      ok = sh.randomize();
      `checkd(ok, 0);
      `checkd(sh.k, 0);
      sh.gate = 1'b1;
      ok = sh.randomize();
      `checkd(ok, 0);
      `checkd(sh.k, 0);
      `checkd(sh.s.h.x, 5);
    end
    ah.sa[1].h = new;
    ah.sa[1].h.x = 4'd1;
    ah.sa[0].y = 4'd6;
    ok = ah.randomize();
    `checkd(ok, 0);
    `checkd(ah.sa[1].h.x, 1);
    `checkd(ah.sa[0].y, 6);
    nh.n.in.h = new;
    nh.n.in.h.x = 4'd12;
    ok = nh.randomize();
    `checkd(ok, 0);
    `checkd(nh.n.in.h.x, 12);
    eh.sa[0].h = new;
    eh.sa[1].h = new;
    eh.sa[0].h.x = 4'd1;
    eh.sa[1].h.x = 4'd2;
    ok = eh.randomize();
    `checkd(ok, 0);
    `checkd(eh.sa[0].h.x, 1);
    `checkd(eh.sa[1].h.x, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
