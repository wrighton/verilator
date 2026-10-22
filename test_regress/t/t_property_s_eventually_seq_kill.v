// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// s_eventually under an antecedent of several matches, and of a non-overlapped implication,
// with $assertkill and $asserton just before $finish, which compiles and runs

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  initial begin
    #302 $assertkill;
    #1 $asserton;
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc >= 3) ##[1:2] 1 |-> s_eventually (cyc == 100))
  else $display("EOS ranged");
  assert property (@(posedge clk) (cyc >= 3) |=> s_eventually (cyc == 100))
  else $display("EOS non-overlapped");
endmodule
