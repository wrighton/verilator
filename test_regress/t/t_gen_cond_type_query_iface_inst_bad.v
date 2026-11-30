// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type query in a generate condition of a member of a parameterized interface instance below
// a module instance, which is specialized with that module, still to come

interface bus #(
    parameter int W = 4
) ();
  logic [W-1:0] d;
endinterface

module sub;
  bus #(.W(9)) b9 ();
endmodule

module psub #(
    parameter int P = 1
) ();
  bus #(.W(P + 20)) bp ();
endmodule

module t;
  sub s ();
  psub #(.P(3)) ps ();
  if ($bits(s.b9.d) == 9) begin : g_sub
  end
  if ($bits(ps.bp.d) == 23) begin : g_psub
  end
endmodule
