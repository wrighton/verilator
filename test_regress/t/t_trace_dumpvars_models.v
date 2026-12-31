// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define STRINGIFY(x) `"x`"

module t (
    input clk,
    input [7:0] a
);
  reg [7:0] r = 0;
  always @(posedge clk) r <= r + a;
  wire [7:0] only_traced = r * 3;
  initial begin
    $dumpfile({`STRINGIFY(`TEST_OBJ_DIR), "/simx.vcd"});
    $dumpvars;
  end
endmodule
