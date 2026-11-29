// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of a negated consequent still waiting at the end of simulation fails there, as its
// weak operand holds (IEEE 1800-2023 16.12.3, F.5.3): each of the 21 attempts started on the
// last 21 ticks. Not if disabled or killed first; $assertoff and $assertfailoff do not stop the
// attempts in flight, which then fail, but an attempt started with its fail action off does not
// (IEEE 1800-2023 20.11, 20.12)

module t (
    input clk
);
  int cyc = 0;
  logic rst = 0;
  always @(posedge clk) cyc <= cyc + 1;
`ifdef T_EARLY_FAILOFF
  // Before the attempts start, so none of them fails at the end
  initial $assertfailoff;
`endif
  // Between clock edges, just before the end
  always @(negedge clk) begin
    if (cyc == 30) begin
`ifdef T_DISABLE
      rst = 1;
`elsif T_KILL
      $assertkill;
      $asserton;
`elsif T_FAILOFF
      $assertfailoff;
`elsif T_ASSERTOFF
      $assertoff;
`endif
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) disable iff (rst)
                   (cyc >= 3) [-> 1: 2] |-> not (1'b1 ##[1:20] (cyc == 100)))
  else $display("fail");
endmodule
