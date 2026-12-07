// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Calls of 'randomize() with' of the same constraints as the object's, after calls of
// randomize() of the object, sample the solutions uniformly, as those calls do
module t;
  class C;
    rand bit [2:0] a;
    rand bit [2:0] b;
    constraint c {a == 0 || b == 0;}
    constraint c_soft {soft a == 3'd3;}
    constraint c_off {disable soft a;}
  endclass

  localparam int NUM_SOLUTIONS = 15;
  localparam int NUM_ITERS = 25 * NUM_SOLUTIONS;

  initial begin
    automatic C c = new;
    automatic int ok;
    repeat (16) begin
      ok = c.randomize();
      `checkd(ok, 1);
    end
    for (int i = 0; i < NUM_ITERS; ++i) begin
      ok = c.randomize() with {disable soft a;};
      `checkd(ok, 1);
      `checkd(c.a == 0 || c.b == 0, 1'b1);
      $display("%0d", {c.a, c.b});
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
