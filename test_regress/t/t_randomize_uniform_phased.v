// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Checks that a solve phase by phase (solve...before) of scalars, with a soft constraint
// the relaxation drops, samples its solutions uniformly: each value of the first layer
// leaves as many values of the second, so solving the first before the second keeps the
// pairs uniform. Each sample is printed for the driver to check the distribution. Constraints
// that always hold make the solve one whose logic is probed (see t_randomize_phased_logic).

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  class C;
    rand bit [2:0] a;
    rand bit [2:0] b;
    bit [9:0] pad[1000];
    constraint c {
      b != a;
      soft b == a;
      solve a before b;
      foreach (pad[i]) 10'(a) != pad[i];
    }
    function new;
      foreach (pad[i]) pad[i] = 10'(i + 8);
    endfunction
  endclass

  localparam int NUM_SOLUTIONS = 56;  // 8 values of a, each with 7 of b
  localparam int NUM_ITERS = 25 * NUM_SOLUTIONS;

  initial begin
    automatic C c = new;
    automatic int ok;
    for (int i = 0; i < NUM_ITERS; ++i) begin
      ok = c.randomize();
      `checkd(ok, 1);
      if (c.b == c.a) `stop;
      $display("%0d", {c.a, c.b});
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
