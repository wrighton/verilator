// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A process runs a second model, of another context, which ends the simulation

module t (
    input clk
);
  import "DPI-C" context function int run_inner();

  int cyc = 0;
  int result = 0;
  bit inner = 0;
  logic [31:0] state[64];

  initial begin
    inner = $test$plusargs("inner") != 0;
    foreach (state[i]) state[i] = i;
  end

  for (genvar i = 0; i < 64; ++i) begin : gen_state
    always @(posedge clk) state[i] <= state[(i+1)%64] * 32'd1664525 + state[(i+7)%64];
  end
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 3 && inner) $stop;
    if (cyc == 9) $finish;
  end
  always @(posedge clk) if (cyc == 5 && !inner) result <= run_inner();
endmodule
