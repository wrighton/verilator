// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Attempts of an antecedent of several matches whose strong consequent is pending at the end of
// simulation fail there, each line "EOS" of the output (IEEE 1800-2023 16.12.12, 16.12.13), but
// not the attempts a disable iff rising just before $finish ends (16.12.1), whether between
// clock events or on one. The antecedent matches on every tick from tick 3, the consequent
// never, so each of the 30 attempts of the 30 ticks is pending at the end.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic rstAsync = 0;
  logic rstSync = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 28) rstSync <= 1;
  end
  initial begin
    #302 rstAsync = 1;
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> s_eventually (cyc == 100))
  else $display("EOS s_eventually");
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> (cyc < 200) s_until (cyc == 100))
  else $display("EOS s_until");
  assert property (@(posedge clk) disable iff (rstAsync) (cyc >= 3) [-> 1:2] |->
                   s_eventually (cyc == 100))
  else $display("EOS disabled between clock events");
  assert property (@(posedge clk) disable iff (rstSync) (cyc >= 3) [-> 1:2] |->
                   s_eventually (cyc == 100))
  else $display("EOS disabled on a clock event");
endmodule
