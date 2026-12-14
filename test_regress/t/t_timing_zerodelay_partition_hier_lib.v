// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  logic [7:0] q = 8'd0;
  logic [7:0] base;
  function automatic logic [7:0] inc(input logic [7:0] v);
    /*verilator no_inline_task*/
    return v + 8'd1;
  endfunction
  initial base = 8'd2;
  always_ff @(posedge clk) q <= inc(din);
  assign dout = q + base;
endmodule
