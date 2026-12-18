// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// Simulation ends with no event left, also with an attempt of s_until pending, which then
// decides at the end of simulation (IEEE 1800-2023 16.12.13)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  // Fails at the end
  assert property (@(posedge clk) h s_until b)
  else $display("[%0t] s_until failed", $time);
  assert property (@(posedge clk) h s_until_with b)
  else $display("[%0t] s_until_with failed", $time);

  initial begin
    #1 clk = 1;
    #1 clk = 0;
  end
  final $write("*-* All Finished *-*\n");
endmodule
