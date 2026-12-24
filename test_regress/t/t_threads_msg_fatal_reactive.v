// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The program runs in the Reactive region, after the $fatal of the same time step ended the
// simulation, so neither prints
program automatic p;
  initial begin
    #15;
    $display("[%0t] program", $time);
    $finish;
  end
endprogram

module t;
  bit clk;
  always #1 clk = !clk;
  p pp ();
  always @(posedge clk) if ($time == 15) $fatal(1, "DUT");
  always @(posedge clk) begin
    if ($time == 51) $display("[%0t] late", $time);
    if ($time == 31) $finish;
  end
endmodule
