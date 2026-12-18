// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort over an implication of an intersect antecedent fails each attempt it rejects

module t;
  bit clk, a, d, b, p;
  int passes, fails;

  assert property (@(posedge clk) sync_reject_on (b) ((a [* 2] intersect (a ##1 d)) |-> always p))
    ++passes;
  else ++fails;

  initial begin
    {b, p, d, a} = 4'b0111;
    // Two attempts match their antecedents and stay in the always, a third is in its
    // antecedent, and a fourth starts, which the abort rejects together
    repeat (3) begin
      #3 clk = 1;
      #2 clk = 0;
      `checkd(fails, 0);
      #3;
    end
    b = 1;
    #3 clk = 1;
    #2 clk = 0;
    `checkd(passes, 0);
    `checkd(fails, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
