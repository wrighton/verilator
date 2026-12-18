// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input h,
    input b
);
  // Its clock, inferred from a procedure with a blocking timing control, is reported on the
  // line of the assertion, which a waiver of that line covers
  always @(posedge clk) begin
    #1;
    assert property (  // The operand on the next line
    h s_until b);
  end
endmodule
