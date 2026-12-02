// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt a reject_on rejects on a tick its disable iff holds is disabled, so does not fail
// (IEEE 1800-2023 16.12.14, 16.15)

module t (
    input clk
);
  int cyc = 0;
  // The attempt of tick 2 starts, is rejected by f and disabled by r on that tick; every other
  // attempt succeeds vacuously
  wire a = cyc == 2;
  wire f = cyc == 2;
  wire r = cyc == 2;
  wire b = 1'b0;
  wire c = 1'b0;

  int fails = 0;
  assert property (@(posedge clk) disable iff (r) reject_on (f) (a |-> b ##1 c))
  else ++fails;

  // Inputs change away from the clock edge, as disable iff is not sampled
  always @(negedge clk) begin
    ++cyc;
    if (cyc == 6) begin
      `checkd(fails, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
