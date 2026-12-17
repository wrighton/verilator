// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt deciding on its own tick starts as the assertion controls are in the Observed
// region of the tick (IEEE 1800-2023 20.11): not after a control called before a tick and
// undone in a later region of its time step, and after one called between ticks

module first (
    input clk
);
  int fails = 0;
  // Fails on its tick, as its operand passes vacuously
  assert property (@(posedge clk) not (1'b0 |-> ##1 1'b1))
  else ++fails;
endmodule

module t;
  logic clk = 0;

  first transient (.*);
  first between (.*);

  always @(posedge clk) begin
    if ($time == 15) begin
      #0;
      $assertoff(0, transient);
    end
  end

  initial begin
    $assertoff(0, transient);
    // Ticks at 5, 15 and 25
    #5 clk = 1;
    #5 clk = 0;
    #2 $assertoff(0, between);
    #3 $asserton(0, transient);
    clk = 1;
    #5 clk = 0;
    #5 clk = 1;
    #5 clk = 0;
    // Of none, off in the Observed region of each tick, or of the first tick
    `checkd(transient.fails, 0);
    `checkd(between.fails, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
