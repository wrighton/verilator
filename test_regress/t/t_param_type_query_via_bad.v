// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type query of a member of an interface instance reaching a parameter value through a
// localparam, where the instance, connected through a generate block, cannot be specialized yet

interface bus #(
    parameter int W = 4
) (
    input logic c
);
  logic [W-1:0] d;
endinterface

module sizer #(
    parameter int W = 1
) ();
  logic [W-1:0] v;
endmodule

module t;
  localparam int LP = $bits(b.d);
  sizer #(.W(LP)) sz ();
  bus #(.W(9)) b (.c(g.c));
  if (1) begin : g
    logic c;
  end
endmodule
