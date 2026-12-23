// DESCRIPTION: Verilator: Verilog Test module
//
// Interface ports of the instances of a module bound by an upward name to the interface instance
// of one instance are not taken for the interface instance of each
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  tri0 w;
endinterface

module A (
    ifc p,
    input logic e
);
  assign p.w = e ? 1'b1 : 1'bz;
endmodule

module B (
    input logic [1:0] e
);
  ifc u ();
  A a (
      t.x.u,
      e[0]
  );
  A z (
      t.x.u,
      e[1]
  );
endmodule

module t (
    input logic [3:0] e,
    output wire [3:0] o
);
  B x (e[1:0]);
  B y (e[3:2]);
  assign o = {2'b0, y.u.w, x.u.w};
endmodule
