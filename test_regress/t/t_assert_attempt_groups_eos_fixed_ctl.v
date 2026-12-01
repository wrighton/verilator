// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Assertion controls on a clock edge, global and scoped, for attempts of an antecedent of one
// match on a later tick whose strong consequent is pending at the end of simulation
// (IEEE 1800-2023 20.11): each line "EOS" of the output is the failure of an attempt there.
// On tick 20 an $assertkill of k ends its attempts in flight, and an $assertoff of o leaves
// them, both starting none until the $asserton of all on tick 25: g fails 26 times, o 17 + 4,
// of the ticks 3 to 19 and 25 to 28, and k 3, of the ticks 26 to 28, as with an antecedent of
// one tick, which V3AssertPre lowers.

module sub (
    input clk,
    input int cyc
);
  assert property (@(posedge clk) (cyc >= 3) ##1 1 |-> s_eventually (cyc == 100))
  else $display("EOS %m");
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 20) begin
      $assertkill(0, t.k);
      $assertoff(0, t.o);
    end
    if (cyc == 25) $asserton;
  end
  initial begin
    #302 $write("*-* All Finished *-*\n");
    $finish;
  end

  sub g (.*);
  sub k (.*);
  sub o (.*);
endmodule
