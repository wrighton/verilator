// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of s_until that passed on a tick does not fail at the end of simulation, also with
// its pass action still waiting at a $finish (IEEE 1800-2023 16.12.12, F.5.3)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  assert property (@(posedge clk) h s_until b) begin
    $display("[%0t] s_until passed", $time);
    #20;
  end
  else $display("[%0t] s_until failed", $time);

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    b = 1;
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
