// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on in the consequent of an implication after a multi-cycle antecedent accepts the
// attempt in flight, which passes, on the tick the attempt starting there succeeds vacuously
// (IEEE 1800-2023 16.12.14, 16.14.1)

module t (
    input clk
);
  int cyc = 0;
  // The consequent of the attempt of tick 0 starts on tick 2, where r accepts it
  wire a = cyc == 0;
  wire b = cyc == 1;
  wire r = cyc == 2;
  wire c = 1'b0;
  wire d = 1'b0;

  int acceptTickPasses = 0;
  assert property (@(posedge clk) a ##1 b |=> accept_on (r) (c ##1 d)) begin
    if (r) ++acceptTickPasses;
  end

  always @(negedge clk) begin
    ++cyc;
    if (cyc == 6) begin
      `checkd(acceptTickPasses, 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
