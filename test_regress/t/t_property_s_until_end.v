// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Simulation ends with no event left, also with an attempt of s_until pending, which then
// fails at the end of simulation, also where its right operand holds only after the last tick
// (IEEE 1800-2023 16.12.12, F.5.3)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  bit late = 0;

  // Fail at the end
  assert property (@(posedge clk) h s_until b)
  else $display("[%0t] s_until failed", $time);
  assert property (@(posedge clk) h s_until_with b)
  else $display("[%0t] s_until_with failed", $time);
  assert property (@(posedge clk) h s_until late)
  else $display("[%0t] s_until of a late operand failed", $time);
  assert property (@(posedge clk) h s_until_with late)
  else $display("[%0t] s_until_with of a late operand failed", $time);

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    #1 late = 1;
    // A later event, so the end is after the change of the operand
    #1;
  end
  final $write("*-* All Finished *-*\n");
endmodule
