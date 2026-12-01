// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A cover sequence of a consecutive repetition of no upper bound whose operand holds on every
// tick matches each attempt started on each tick (IEEE 1800-2023 16.14.3), so more times than its
// 32-bit coverage counts: the coverage stays at its maximum (see the .py).

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit b = 1;
  c_sat: cover sequence (@(posedge clk) b [* 2:$]);
  initial begin
    // 99999 ticks match 99999 * 100000 / 2 times
    repeat (100000) @(negedge clk);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
