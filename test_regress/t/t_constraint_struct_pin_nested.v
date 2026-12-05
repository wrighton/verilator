// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unpacked struct of rand_mode(0) compared in the constraint of an object randomized through
// the handle of its parent, so a global constraint names it, read through that handle

typedef struct {
  bit [3:0] a;
  bit [3:0] b;
} st_t;

class Item;
  rand st_t s;
  st_t want;
  rand bit [3:0] k;
  constraint c {
    (s == want) -> k == 4'd1;
    !(s == want) -> k == 4'd2;
  }
endclass

class Top;
  rand Item it;
  constraint c {it.k < 4'd5;}
  function new;
    it = new;
  endfunction
endclass

module t;
  initial begin
    automatic Top tp = new;
    int ok;
    tp.it.want = '{a: 4'd3, b: 4'd4};
    tp.it.s = tp.it.want;
    tp.it.s.rand_mode(0);
    ok = tp.randomize();
    // The struct of rand_mode(0) keeps its value; k is 1 as it equals want, or, if the call
    // failed, keeps its value (IEEE 1800-2023 18.6.3)
    `checkd(tp.it.s.a, 4'd3);
    `checkd(tp.it.s.b, 4'd4);
    `checkd(tp.it.k, ok != 0 ? 4'd1 : 4'd0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
