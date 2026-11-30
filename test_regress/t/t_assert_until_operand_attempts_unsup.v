// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, c, d;
  int n;

  // A strong until as an operand of a property 'and', 'or' or if/else
  assert property (@(posedge clk) c |-> (a and (b s_until !d)));
  assert property (@(posedge clk) (b s_until_with !d) or a);
  assert property (@(posedge clk) c |-> if (a) (b s_until !d) else d);

  // Accepted: a negated until, and a strong until after a nested implication or a multi-cycle
  // antecedent
  assert property (@(posedge clk) c |-> not (b until !d)) n++;
  assert property (@(posedge clk) c |-> nexttime [2] (b s_until !d));
  assert property (@(posedge clk) (c ##2 1'b1) |-> (b s_until_with !d));
  assert property (@(posedge clk) (c ##2 1'b1) |-> (b s_until !d)) n++;
endmodule
