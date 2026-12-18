// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop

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

  initial begin
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    a = 0;
    e = 0;
    repeat (3) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    // The attempts matching their antecedents on the first two ticks fail on the third, where
    // e falls; as their attempts are not told apart, only that each assertion fails is checked
    if (wfails == 0) `stop;
    if (ffails == 0) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
