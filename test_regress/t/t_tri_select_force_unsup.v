// DESCRIPTION: Verilator: Force of a bit of a tristate net with drivers of its bits
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input [3:0] en,
    input [3:0] d,
    output [3:0] o
);
  wire [3:0] v;
  for (genvar i = 0; i < 4; ++i) begin : gen_v
    assign v[i] = en[i] ? d[i] : 1'bz;
  end
  // A force and a release of a bit of the net are not continuous drivers of it
  initial begin
    force v[1] = 1'b1;
    release v[1];
  end
  assign o = v;
endmodule
