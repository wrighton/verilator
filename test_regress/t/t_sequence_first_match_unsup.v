// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, c, d, e;
  // A wait of a bounded number of ticks, followed by another element
  assert property (@(posedge clk) a |-> first_match(b ##[1:3] c) ##1 d);
  assert property (@(posedge clk) first_match(##[0:2] b) ##1 c |-> d);
  // A repetition with an empty match
  assert property (@(posedge clk) a |-> first_match(b [* 0:2]) ##1 c);
  // Operands other than a repetition or a ranged cycle delay of a boolean
  assert property (@(posedge clk) a |-> first_match((b ##1 c) or (c ##[1:2] d)) ##1 e);
  assert property (@(posedge clk) a |-> first_match(##[1:$] (b ##1 c)) ##1 d);
  assert property (@(posedge clk) a |-> first_match((b ##[1:2] c) ##[1:$] d) ##1 e);
  // Not after a prefix of several lengths, a ranged delay or an 'or', nor of a tail other
  // than a repetition
  assert property (@(posedge clk) first_match(a [* 1:2] ##1 c [* 1:3]) |-> d);
  assert property (@(posedge clk) first_match(a ##[1:2] c [* 1:3]) |-> d);
  assert property (@(posedge clk) first_match((a or b) ##1 c [* 1:3]) |-> d);
  assert property (@(posedge clk) first_match(a ##1 (b ##[1:2] c)) |-> d);
  // Nor after a prefix with an 'or' inside it
  assert property (@(posedge clk) first_match(((a or b) ##1 c) ##1 d [* 1:3]) |-> e);
  // Not reported: a declaration is lowered where it is instantiated, here ending a property
  sequence s_or;
    first_match((b ##1 c) or (c ##[1:2] d));
  endsequence
  assert property (@(posedge clk) a |-> s_or);
  // Not reported: first_match of a first_match ending a property is that first_match
  assert property (@(posedge clk) a |-> first_match(first_match((b ##1 c) or (b ##2 d))));
  // Not reported: a repetition with an empty match ending a property, or in a cover sequence
  assert property (@(posedge clk) a |-> first_match(b [* 0:2]));
  assert property (@(posedge clk) a |-> c ##1 first_match(b [* 0:2]));
  assert property (@(posedge clk) a |-> first_match(c ##1 b [* 0:2]));
  cover sequence (@(posedge clk) first_match(b [* 0:2]) ##1 c);
endmodule
