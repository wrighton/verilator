// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkpos(gotv) do if ((gotv) <= 0) begin $write("%%Error: %s:%0d:  got=%0d exp>0\n", `__FILE__,`__LINE__, (gotv)); `stop; end while(0);
// verilog_format: on

// Aborts over implications into an always too large to tell their attempts apart still decide
// them (IEEE 1800-2023 16.12.11, 16.12.14)

module t;
  logic clk = 0;
  bit a = 1;
  bit b = 0;
  bit c = 0;
  bit e = 1;

  // An always of more ticks than the attempts can tell apart fails where its operand does
  int wfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (a [* 2] |-> (always[0: 64] e)))
  else ++wfails;

  // An antecedent of many alternatives fused builds in bounded time and memory
  int ffails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (((a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2])) |-> (always e)))
  else ++ffails;

  // So does one of many ranges of delays fused
  int rfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (((a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e) ##0 (a ##[0:2] e)) |-> (always e)))
  else ++rfails;

  // One of fewer fused alternatives still tells its attempts apart
  int gfails = 0;
  bit gb = 0;
  bit ge = 0;
  assert property (@(posedge clk) sync_reject_on (gb) (((a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2])) |-> ge [-> 1]))
  else ++gfails;

  // So does an 'and' of two such antecedents, of a product too large to build
  int pfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) ((((a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2])) and ((e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]) ##0 (e [* 1:2] or c [* 1:2]))) |-> (always e)))
  else ++pfails;

  initial begin
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    a = 0;
    e = 0;
    gb = 1;
    repeat (3) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    // The attempts matching their antecedents on the first two ticks fail on the third, where
    // e falls; only that each assertion fails is checked, as some do not tell them apart
    `checkpos(wfails);
    `checkpos(ffails);
    `checkpos(rfails);
    `checkpos(pfails);
    // The five attempts fail on the abort, each once
    `checkd(gfails, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
