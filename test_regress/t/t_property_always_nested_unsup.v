// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  logic a, b, abrt;

  // An unbounded always is supported as a whole property or consequent only
  assert property (@(posedge clk) (always a) and b);
  assert property (@(posedge clk) (always a) or b);
  assert property (@(posedge clk) b or (always [0:$] a));
  assert property (@(posedge clk) sync_reject_on (abrt) (a and always [1:$] b));
  assert property (@(posedge clk) not always a);
  assert property (@(posedge clk) a |-> not always b);
  assert property (@(posedge clk) accept_on (abrt) (a |-> always b));
  assert property (@(posedge clk) reject_on (abrt) (a |-> always b));
  assert property (@(posedge clk) (a |-> always b) and (abrt |-> always b));
  assert property (@(posedge clk) (a |-> always [1:$] b) and abrt);
  assert property (@(posedge clk) (a |-> always b) or abrt);
  assert property (@(posedge clk) a |-> (abrt |-> always b));
  assert property (@(posedge clk) a |=> (abrt |-> always b));

endmodule
