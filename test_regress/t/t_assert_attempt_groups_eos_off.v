// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertoff just before $finish leaves the attempts in flight (IEEE 1800-2023 20.11): the
// 30 attempts of an antecedent of several matches whose strong consequent is pending at the end
// of simulation still fail there, each line "EOS" of the output.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  initial begin
    #302 $assertoff;
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> s_eventually (cyc == 100))
  else $display("EOS s_eventually");
endmodule
