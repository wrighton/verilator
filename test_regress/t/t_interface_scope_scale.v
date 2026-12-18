// DESCRIPTION: Verilator: Verilog Test module
//
// Many interface instances, each with a modport and a reference through a virtual interface
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc (
    input logic clk,
    input logic [3:0] d
);
  logic [7:0] x;
  always @(posedge clk) x[7:4] <= d;
  modport mp(input x);
endinterface

module t #(
    parameter int N = 4
) (
    input logic clk,
    input logic [3:0] a,
    input logic [3:0] d,
    output logic kz
);
  ifc i[N] (
      .clk(clk),
      .d(d)
  );
  virtual ifc v[N];
  for (genvar k = 0; k < N; ++k) begin : g
    initial v[k] = i[k];
    always @(a) v[k].x[3:0] <= a;
  end
  always @(posedge clk) kz <= d[0];
endmodule
