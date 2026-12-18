// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pass action control applies to an attempt from its start, also where an abort over an
// implication into an always ends it (IEEE 1800-2023 16.12.14, 20.11)

module t;
  logic clk = 0;
  bit a = 1;
  bit b = 0;
  bit e = 1;

  int passes = 0;
  assert property (@(posedge clk) sync_accept_on (b) (a [* 2] |-> (always e))) begin
    ++passes;
  end

  initial begin
    // The attempt of the first tick starts with its pass action off
    $assertpassoff;
    #5 clk = 1;
    #5 clk = 0;
    $assertpasson;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(passes, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
