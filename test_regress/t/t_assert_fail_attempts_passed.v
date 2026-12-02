// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of an implication that passed a wait without a bound is not failed by a later
// reject_on, which fails only the attempts in flight (IEEE 1800-2023 16.12.14)

module t (
    input clk
);
  int cyc = 0;
  // The attempt of tick 0 passes on tick 2; on tick 3 the reject fails only the attempt
  // starting there; every other attempt succeeds vacuously
  wire a = cyc == 0 || cyc == 3;
  wire c = cyc == 0;
  wire d = cyc == 2;
  wire f = cyc == 3;

  int passes = 0, fails = 0;
  assert property (@(posedge clk) a |-> reject_on (f) (c ##[2:$] d)) ++passes;
  else ++fails;

  always @(negedge clk) begin
    ++cyc;
    if (cyc == 6) begin
      `checkd(fails, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
