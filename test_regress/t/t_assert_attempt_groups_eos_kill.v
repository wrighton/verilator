// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill just before $finish ends the attempts in flight of an antecedent of several
// matches, so their strong consequents pending at the end of simulation do not fail there
// (IEEE 1800-2023 20.11); the output has no line "EOS".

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

  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> s_eventually (cyc == 100))
  else $display("EOS s_eventually");
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> (cyc < 200) s_until (cyc == 100))
  else $display("EOS s_until");
endmodule
