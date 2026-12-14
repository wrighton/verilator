// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface inner_if #(
    parameter int N = 2
);
  logic [N-1:0] v;
endinterface

interface outer_if #(
    parameter int L = -5,
    parameter int R = -4
);
  inner_if #(3) inner[0:1] ();
  inner_if #(3) multi[0:1][2:1] ();
  inner_if #(3) neg[-1:0] ();
  inner_if #(3) param[L:R] ();
endinterface

module t;
  outer_if u ();
  // Bad: no element 7 of the interface array
  localparam type Q = type(u.inner[7].v);
  if ($bits(Q) == 3) begin : g
  end
  // Bad: no element -1, and no element 3 in the second dimension
  localparam type QN = type(u.multi[-1][1].v);
  localparam type QM = type(u.multi[0][3].v);
  if ($bits(QN) == 3 && $bits(QM) == 3) begin : gm
  end
  // Bad: no element -5 of '[-1:0]', and none -7 of '[L:R]'
  localparam type QB = type(u.neg[-5].v);
  localparam type QP = type(u.param[-7].v);
  if ($bits(QB) == 3 && $bits(QP) == 3) begin : gb
  end
endmodule
