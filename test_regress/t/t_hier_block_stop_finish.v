// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block fails, then another finishes the simulation in the same time step

module t (
    input clk
);
  int cyc = 0;
  logic failed;

  always_ff @(posedge clk) cyc <= cyc + 1;

  Checker chk (.*);
  Ender ender (.*);

  // Work for the other threads
  logic [31:0] state[64];
  initial foreach (state[i]) state[i] = i;
  for (genvar i = 0; i < 64; ++i) begin : gen_state
    always @(posedge clk) state[i] <= state[(i+1)%64] * 32'd1664525 + state[(i+7)%64];
  end
endmodule

module Checker (
    input clk,
    input int cyc,
    output logic failed
);
  /*verilator hier_block*/
  string how = "";
  initial begin
    void'($value$plusargs("how=%s", how));
    failed = 0;
  end
  always @(posedge clk) begin
    if (cyc == 5) begin
      failed = 1;
      if (how == "stop") $stop;
      if (how == "fatal") $fatal(1, "Fatal in block");
      if (how == "assert") assert (cyc != 5) else $error("Failed in block");
    end
  end
endmodule

module Ender (
    input failed
);
  /*verilator hier_block*/
  always @(posedge failed) $finish;
endmodule
