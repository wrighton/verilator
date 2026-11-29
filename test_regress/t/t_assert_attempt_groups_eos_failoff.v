// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The fail action of an attempt pending at the end of simulation follows the fail action
// control at the start of the attempt, as an attempt executing is not affected by a later one
// (IEEE 1800-2023 20.11): the 30 attempts of the assertions, started with the fail action on,
// each fail there after it is turned off, each line "EOS" of the output; those of the
// assumptions, started with it off, do not after it is turned on again.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  initial begin
    // FailOff (9) and FailOn (8) of concurrent assertions (1), of assert (1) or assume (4)
    $assertcontrol(9, 1, 4);
    #302 $assertcontrol(9, 1, 1);
    $assertcontrol(8, 1, 4);
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> s_eventually (cyc == 100))
  else $display("EOS assert s_eventually");
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> (cyc < 200) s_until (cyc == 100))
  else $display("EOS assert s_until");
  assume property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> s_eventually (cyc == 100))
  else $display("EOS assume s_eventually");
  assume property (@(posedge clk) (cyc >= 3) ##1 1 |-> s_eventually (cyc == 100))
  else $display("EOS assume fixed s_eventually");
endmodule
