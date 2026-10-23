// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  // a, b, c per cycle
  bit [2:0] trace[12] = '{3'b100, 3'b001, 3'b000, 3'b011, 3'b111, 3'b001, 3'b010, 3'b100, 3'b111,
                          3'b000, 3'b000, 3'b000};
  logic a, b, c;
  assign {a, b, c} = trace[cyc];

  // The attempt of cycle 7 has a and not b, so it succeeds vacuously in the implication and
  // passes (IEEE 1800-2023 16.12.5, 16.12.7)
  bit passed[12];
  int fails = 0;
  assert property (@(posedge clk) disable iff (cyc > 9) a and (b |=> c)) begin
    if (cyc > 0) passed[cyc - 1] = 1;
  end
  else ++fails;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 11) begin
      // Known limit: with a pass action and an implication, the operands of the 'and' are
      // combined, which does not run the pass action of every vacuous success
      `checkd(passed[7], 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
