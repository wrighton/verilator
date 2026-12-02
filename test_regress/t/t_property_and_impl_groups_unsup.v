// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  bit a, b, c, d, e, f, r;

  // A property 'and' of an until (IEEE 1800-2023 16.12.5, 16.12.12) and of an 'and' of two
  // implications (16.12.7), which attempt groups do not take
  assert property (@(posedge clk) (a until b) and ((c |-> d) and (e |-> f)));
  // A property 'and' of an implication of an until and of a sync_accept_on (16.12.14) operand,
  // which attempt groups do not take beside an implication
  assert property (@(posedge clk) (sync_accept_on (r) (b ##[1:2] c)) and (a |-> (d until e)));
endmodule
