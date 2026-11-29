// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Attempts of an antecedent of one match on a later tick whose strong consequent is pending at
// the end of simulation each fail there, each line "EOS" of the output (IEEE 1800-2023 16.12.12,
// 16.12.13): 26 attempts of the ticks 3 to 28 match by tick 29, the last, and of a
// non-overlapped implication, 25 attempts start an obligation by then. Booleans and constants.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  initial begin
    #302 $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> s_eventually (cyc == 100))
  else $display("EOS s_eventually");
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> (cyc < 200) s_until (cyc == 100))
  else $display("EOS s_until");
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> (cyc < 200) s_until_with (cyc == 100))
  else $display("EOS s_until_with");
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> s_eventually 1'b0)
  else $display("EOS constant s_eventually");
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> 1'b1 s_until 1'b0)
  else $display("EOS constant s_until");
  assert property (@(posedge clk) (cyc >= 3) ##1 (cyc >= 4) |=> s_eventually (cyc == 100))
  else $display("EOS non-overlapped");
  // Obligations ending before the end of simulation do not fail there
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> s_eventually (cyc >= 10))
  else $display("EOS resolved");
endmodule
