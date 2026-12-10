// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process makes a rising edge of a clock and then awaits its falling edge, and the process
// sensitive to the rising edge sees it, also with other processes on edges of the clock

module t;
  bit clk = 0;
  bit gen_clk = 0;
  bit q_neg = 0;
  bit dummy = 0;
  bit hit = 0;
  always @(negedge clk) begin
    gen_clk = ~gen_clk;
    if (gen_clk) q_neg <= ~q_neg;
  end
  always @(posedge gen_clk) dummy <= ~dummy;
  always @(posedge clk) hit <= 1'b1;
  initial begin
    #1;
    clk = 1'b1;
    @(negedge clk);
  end
  initial begin
    #5;
    `checkd(hit, 1);
    `checkd(q_neg, 0);
    `checkd(dummy, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
