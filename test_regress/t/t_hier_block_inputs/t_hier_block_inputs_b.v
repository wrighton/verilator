// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1us / 1us

module tbi_blk_b (
    input nib_t i,
    output logic [7:0] o,
    output int ns_x1000
);
  /*verilator hier_block*/
  import tbi_imp_pkg::*;
  logic [7:0] s;
  tbi_ifc u_ifc ();
  nib_t f;
  tbi_fifo #(
      .T(nib_t)
  ) u_fifo (
      .i(i),
      .o(f)
  );
  nib_t g;
  tbi_leaf u_leaf (
      .i(f),
      .o(g)
  );
  tbi_sub_b u_sub (
      .i(g),
      .o(s)
  );
  assign u_ifc.v = s + tbi_cls_pkg::E_TWO;
  // Not a multiple of this module's precision, but of the whole design's
  assign ns_x1000 = int'(1500ns * 1000.0);
  tbi_ifc_read u_read (
      .ifc(u_ifc),
      .o(o)
  );
endmodule
