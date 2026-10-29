// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  logic a, b;

  // An unbounded always declared in a property instance under an implication, also without a
  // range
  property p_rng;
    always [0:$] a;
  endproperty
  assert property (@(posedge clk) b |-> p_rng);
  property p_bare;
    always a;
  endproperty
  assert property (@(posedge clk) b |-> p_bare);
  assert property (@(posedge clk) b |=> p_bare);

endmodule
