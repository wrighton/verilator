// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    inout wire [3:0] p,
    inout wire [3:0] q  /*verilator public_flat_rd*/
);
  alias p = q;
endmodule

module t;
  wire [3:0] a;
  wire [3:0] b;
  sub u_sub (
      .p(a),
      .q(b)
  );
  assign a = 4'h2;
endmodule
