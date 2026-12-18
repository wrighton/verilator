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

  // So do a fusion and an 'and' of alternatives of too many transitions to build
  bit [19:0] x = '1;
  bit [19:0] y = '1;
  int xfails = 0;
  int yfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) ((((x[0] ##1 y[0]) or (x[1] ##2 y[1]) or (x[2] ##3 y[2]) or (x[3] ##4 y[3]) or (x[4] ##5 y[4]) or (x[5] ##1 y[5]) or (x[6] ##2 y[6]) or (x[7] ##3 y[7]) or (x[8] ##4 y[8]) or (x[9] ##5 y[9]) or (x[10] ##1 y[10]) or (x[11] ##2 y[11]) or (x[12] ##3 y[12]) or (x[13] ##4 y[13]) or (x[14] ##5 y[14]) or (x[15] ##1 y[15]) or (x[16] ##2 y[16]) or (x[17] ##3 y[17]) or (x[18] ##4 y[18]) or (x[19] ##5 y[19])) ##0 ((y[0] ##1 x[0]) or (y[1] ##2 x[1]) or (y[2] ##3 x[2]) or (y[3] ##4 x[3]) or (y[4] ##5 x[4]) or (y[5] ##1 x[5]) or (y[6] ##2 x[6]) or (y[7] ##3 x[7]) or (y[8] ##4 x[8]) or (y[9] ##5 x[9]) or (y[10] ##1 x[10]) or (y[11] ##2 x[11]) or (y[12] ##3 x[12]) or (y[13] ##4 x[13]) or (y[14] ##5 x[14]) or (y[15] ##1 x[15]) or (y[16] ##2 x[16]) or (y[17] ##3 x[17]) or (y[18] ##4 x[18]) or (y[19] ##5 x[19]))) |-> (always e)))
  else ++xfails;
  assert property (@(posedge clk) sync_reject_on (b) ((((x[0] ##1 y[0]) or (x[1] ##2 y[1]) or (x[2] ##3 y[2]) or (x[3] ##4 y[3]) or (x[4] ##5 y[4]) or (x[5] ##1 y[5]) or (x[6] ##2 y[6]) or (x[7] ##3 y[7]) or (x[8] ##4 y[8]) or (x[9] ##5 y[9]) or (x[10] ##1 y[10]) or (x[11] ##2 y[11])) and ((y[0] ##1 x[0]) or (y[1] ##2 x[1]) or (y[2] ##3 x[2]) or (y[3] ##4 x[3]) or (y[4] ##5 x[4]) or (y[5] ##1 x[5]) or (y[6] ##2 x[6]) or (y[7] ##3 x[7]) or (y[8] ##4 x[8]) or (y[9] ##5 x[9]) or (y[10] ##1 x[10]) or (y[11] ##2 x[11]))) |-> (always e)))
  else ++yfails;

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
    `checkpos(xfails);
    `checkpos(yfails);
    // The five attempts fail on the abort, each once
    `checkd(gfails, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
