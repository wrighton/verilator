// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Procedural checker instances (IEEE 1800-2023 17.3)

checker chk (logic clk, logic a);
  assert property (@(posedge clk) a);
endchecker

checker chk_noports;
endchecker

module t (
  input clk
);
  logic a, b, c;

  // In an 'if'
  always @(posedge clk) begin
    if (c) chk u_if (clk, a);
  end

  // In a loop
  always @(posedge clk) begin
    for (int i = 0; i < 2; ++i) begin
      chk u_loop (clk, b);
    end
  end

  // In an always_ff, with named connections
  always_ff @(posedge clk) chk u_ff (.clk(clk), .a(a));

  // With an instance range
  always @(posedge clk) chk u_range[1:0] (clk, a);

  // With no connections
  always @(posedge clk) chk_noports u_noports ();

  // With implicit connections
  always @(posedge clk) chk u_star (.*);
endmodule
