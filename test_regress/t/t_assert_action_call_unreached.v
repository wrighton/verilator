// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property that cannot fail, with a fail action calling a function with an argument: the
// action is never reached, and the function's argument goes with it
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit a;
  int passes, fails;
  function automatic void count(int i);
    if (i == 1) passes++;
    else fails++;
  endfunction
  assert property (@(posedge clk) a |-> 1'b1) count(1);
  else count(2);
  assert property (@(posedge clk) 1'b1)
  else count(2);
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= ~a;
    if (cyc == 10) begin
      `checkd(fails, 0);
      `checkd(passes, 10);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
