// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint's expression of values read through a class handle, which formatting it folds,
// guarded against the handle being null (IEEE 1800-2023 18.5.12)

class Leaf;
  rand bit [6:0] x;
endclass

class Reader;
  Leaf leaf;
  rand bit [6:0] v;
  constraint c {
    leaf.x < 7'd5;
    v == leaf.x + 7'd1;
  }
endclass

module t;
  initial begin
    automatic Reader r = new;
    automatic int result;
    r.leaf = new;
    r.leaf.x = 7'd3;
    result = r.randomize();
    `checkd(result, 1);
    `checkd(r.v, 7'd4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
