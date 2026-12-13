// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t #(
    parameter int N = 2,
    parameter int L = 4
) (
    input [30:0] a[N],
    input [30:0] b[N],
    input [30:0] c[N],
    input [30:0] e[L],
    input [30:0] f[L],
    input [6:0] d[L],
    output [6:0] x,
    output [6:0] y,
    output [6:0] z,
    output [6:0] tap[L],
    output [6:0] cancel[L],
    output [30:0] ef[L],
    output [6:0] reuse[L],
    output [6:0] tapb[L],
    output [6:0] reuseb[L],
    output [30:0] na[L],
    output [6:0] tapn[L],
    output [6:0] contra[L],
    output [6:0] tapp[L],
    output [6:0] contrb[L]
);
  // Chains of named partial results, each step combining the previous one
  // with a select at the same position from a different vector
  for (genvar k = 0; k < N; ++k) begin : chain
    wire [6:0] xw;
    wire [6:0] yw;
    wire [6:0] zw;
    if (k == 0) begin : first
      assign xw = a[k][7:1];
      assign yw = b[k][7:1];
      assign zw = c[k][7:1];
    end
    else begin : step
      assign xw = chain[k-1].xw ^ a[k][7:1];
      assign yw = b[k][7:1] & chain[k-1].yw;
      assign zw = chain[k-1].zw | c[k][7:1];
    end
  end
  assign x = chain[N-1].xw;
  assign y = chain[N-1].yw;
  assign z = chain[N-1].zw;

  // Pushing through a result that is also used elsewhere, where the pushed
  // operation cancels, already exists, or is contradictory
  for (genvar k = 0; k < L; ++k) begin : lane
    assign tap[k] = e[k][7:1] ^ d[k];
    assign cancel[k] = e[k][7:1] ^ tap[k];
    assign ef[k] = e[k] ^ f[k];
    assign reuse[k] = f[k][7:1] ^ tap[k];
    assign tapb[k] = f[k][7:1] ^ d[k];
    assign reuseb[k] = e[k][7:1] ^ tapb[k];
    assign na[k] = ~e[k];
    assign tapn[k] = na[k][7:1] & d[k];
    assign contra[k] = e[k][7:1] & tapn[k];
    assign tapp[k] = e[k][7:1] & d[k];
    assign contrb[k] = na[k][7:1] & tapp[k];
  end
endmodule
