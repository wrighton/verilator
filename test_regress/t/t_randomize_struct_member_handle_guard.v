// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint guarded by a state member read through a class handle in a rand unpacked struct

class Obj;
  bit en;
  rand bit [3:0] x;
endclass

typedef struct {rand Obj h;} st_t;
typedef struct {rand st_t in;} nest_t;

class Holder;
  rand st_t s;
  rand bit [3:0] k;
  constraint c_k {
    if (s.h.en) k == 4'd1;
    else k == 4'd2;
  }
endclass

class NestHolder;
  rand nest_t n;
  rand bit [3:0] k;
  constraint c_k {
    if (n.in.h.en) k == 4'd1;
    else k == 4'd2;
  }
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic NestHolder nh = new;
    int ok;
    h.s.h = new;
    h.s.h.en = 1'b1;
    repeat (2) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.k, 1);
    end
    h.s.h.en = 1'b0;
    repeat (2) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.k, 2);
    end
    nh.n.in.h = new;
    nh.n.in.h.en = 1'b1;
    ok = nh.randomize();
    `checkd(ok, 1);
    `checkd(nh.k, 1);
    nh.n.in.h.en = 1'b0;
    ok = nh.randomize();
    `checkd(ok, 1);
    `checkd(nh.k, 2);
    // A null handle read in the guard is an evaluation error (IEEE 1800-2023 18.5.12)
    h.s.h = null;
    ok = h.randomize();
    `checkd(ok, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
