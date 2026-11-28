// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic b, c, e, f, g;
  int n;

  // A 'not' of a multi-cycle operand as an operand of an 'or', an 'and' or an abort is no boolean
  // leaf
  assert property (@(posedge clk) g or (not (reject_on (f) b))) n++;
  else n++;
  assert property (@(posedge clk) (not (accept_on (f) b)) and g);
  assert property (@(posedge clk) g and (not (reject_on (f) (c |-> b))));
  assert property (@(posedge clk) (e ##1 b) or (not (c |=> b)));
  assert property (@(posedge clk) c or not (b ##1 c));
  assert property (@(posedge clk) c or not (b ##[1:2] c));
  assert property (@(posedge clk) g or not (b [*2]));
  assert property (@(posedge clk) sync_reject_on (e) (not (b [-> 2:3])));
  assert property (@(posedge clk) accept_on (e) (not (b [-> 2:3])));
  assert property (@(posedge clk) not (b until c) or c) n++;
  else n++;

endmodule
