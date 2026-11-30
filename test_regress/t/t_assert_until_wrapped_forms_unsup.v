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

  // A strong until as a branch of a property if/else
  assert property (@(posedge clk) c |-> if (a) (b s_until !d) else d);
  assert property (@(posedge clk) c |-> if (a) d else (b s_until_with !d));

  // Accepted: a strong until under a property if without an else, and a negated strong until
  assert property (@(posedge clk) c |-> if (a) (b s_until !d)) n++;
  assert property (@(posedge clk) c |-> not (b s_until !d)) n++;
endmodule
