// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A fail action control applies to an attempt from its start, not to one already executing
// (IEEE 1800-2023 20.11), also where an abort ends the attempts together

module t;
  logic clk = 0;
  bit a = 1;
  bit b = 0;
  bit e = 1;

  int fails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (a [* 2] |-> (always e)))
  else ++fails;
  int wfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (a |-> ##[1:$] !e))
  else ++wfails;

  initial begin
    // The attempt started with the fail action off runs none when rejected
    $assertfailoff;
    #5 clk = 1;
    #5 clk = 0;
    $assertfailon;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(fails, 1);
    `checkd(wfails, 1);
    // The attempt started with it on runs it, though it is off when rejected
    clk = 0;
    b = 0;
    #4 clk = 1;
    #5 clk = 0;
    $assertfailoff;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(fails, 2);
    `checkd(wfails, 2);
    $assertfailon;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
