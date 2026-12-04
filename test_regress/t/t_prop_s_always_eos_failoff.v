// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// s_always attempts pending at $finish do not fail, as they started after $assertfailoff, whose
// control applies to the attempts starting after it (IEEE 1800-2023 20.11). Without it the same
// assertions fail, see t_prop_s_always_eos_count.

`define stop $stop

module t (
    input clk
);

  int cyc = 0;

  assert property (@(posedge clk) s_always[1: 3] 1'b1);
  assert property (@(posedge clk) s_always[1: 3] 1'b1)
  else `stop;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // Before the attempts of this tick start; those started before it completed by tick 7
    if (cyc == 5) $assertfailoff;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
