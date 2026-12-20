// DESCRIPTION: Verilator: Verilog Test module
//
// An error in a design with several instances of one module writing one interface instance
// through the same path is reported as such, with no internal error
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface sif;
  tri1 d;
endinterface

module A (
    sif p,
    input logic e,
    input logic v
);
  assign p.d = e ? v : 1'bz;
endmodule

module t;
  logic [1:0] e = 0, v = 0;
  sif u0 ();
  A a0 (
      .p(u0),
      .e(e[0]),
      .v(v[0])
  );
  A a1 (
      .p(u0),
      .e(e[1]),
      .v(v[1])
  );
  initial undeclared_q_xyz = 1;
endmodule
