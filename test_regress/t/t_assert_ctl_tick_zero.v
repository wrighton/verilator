// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// In a design calling an assertion control, an attempt of a tick at time zero, before any call,
// or after one in its time step not turning assertions off, starts and decides on its tick

module t;
  logic clk = 0;
  int fails = 0;

  // Fails on its tick, as its operand passes vacuously
  assert property (@(posedge clk) not (1'b0 |-> ##1 1'b1))
  else ++fails;

  final $assertoff;

  // Of a tick at time zero with a control called in its time step, which does not turn it off
  int passon_fails = 0;
  assert property (@(posedge clk) not (1'b0 |-> ##1 1'b1))
  else ++passon_fails;
  initial $assertpasson;

  initial begin
    // Ticks at 0 and 10
    clk = 1;
    #5 clk = 0;
    #5 clk = 1;
    #5 clk = 0;
    `checkd(fails, 2);
    `checkd(passon_fails, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
