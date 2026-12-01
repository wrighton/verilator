// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// With an action control task in the design, an accept_on in the consequent of a nonoverlapped
// implication accepts no attempt before its consequent starts (IEEE 1800-2023 16.12.14, 20.11)

module t (
    input clk
);
  int cyc = 0;
  // a and r on tick 1 only: the attempt of tick 1 is neither vacuous nor accepted there, and
  // fails on tick 2 for c; every other attempt succeeds vacuously on its own tick
  wire a = cyc == 1;
  wire r = cyc == 1;
  wire c = 1'b0;
  wire d = 1'b0;

  int acceptTickPasses = 0, fails = 0;
  assert property (@(posedge clk) a |=> accept_on (r) (c ##1 d)) begin
    if (r) ++acceptTickPasses;
  end else begin
    ++fails;
  end
  // Never runs, but makes the controls of the actions of attempts in flight apply
  initial if (cyc < 0) $assertvacuousoff;

  always @(negedge clk) begin
    ++cyc;
    if (cyc == 6) begin
      `checkd(acceptTickPasses, 0);
      `checkd(fails, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
