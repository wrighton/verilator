// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`include "t_hier_block_inputs_g.vh"

module tbi_blk_a #(
    parameter int P = 1,
    parameter int W = UNIT_W,
    parameter type T = unit6_t
) (
    input tbi_pkg::word_t i,
    output tbi_pkg::word_t o,
    output int ns_per_us,
    output bit feature
);
  /*verilator hier_block*/
  import tbi_exp_pkg::*;
  localparam realtime US = 1us;
  tbi_pkg::word_t s;
  logic [3:0] narrow;
  tbi_sub_a u_sub (
      .i(i),
      .o(s)
  );
  assign narrow = s;  // Truncation that the configuration waives
  assign o = s + 8'(P) + `TBI_GUARDED + tbi_cls::k() + {4'h0, narrow & 4'h0};
  assign ns_per_us = int'(US);
  if (P == 1) begin : g_unused
    T v;
    assign v = 6'(unit_fn(W));
  end
`ifdef TBI_FEATURE
  assign feature = 1'b1;
`else
  assign feature = 1'b0;
`endif
endmodule
