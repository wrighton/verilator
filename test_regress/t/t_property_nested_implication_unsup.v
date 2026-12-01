// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  bit a;
  bit b;
  bit c;
  bit d;
  bit e;
  bit f;
  bit dis;

  // An implication in the consequent of an implication whose attempts attempt groups count
  // apart, after an antecedent of several matches, which they do not lower: the merged automaton
  // does not count its attempts apart either (IEEE 1800-2023 16.12.7)
  // With a pass action; with none, its innermost goto repetition never fails, so neither does
  // the assertion (see t_property_nested_goto_fail)
  assert property (@(posedge clk) !e ##[1:2] a |=> (a [= 2] ##1 a |-> e [-> 1])) $display("pass");
  assert property (@(posedge clk) f [-> 1] |=> ((!c) [* 1:3] ##1 c |-> (d) [* 2]));
  // A followed-by into a goto repetition fails where its antecedent does not match
  assert property (@(posedge clk) a ##[1:2] b |-> (c #-# d [-> 1]));
  cover property (@(posedge clk) b [= 1] ##1 !b |=> (c ##1 b |=> c));
  // Formerly in t_assert_nonconsec_rep_unsup as supported, but miscounted
  assert property (@(posedge clk) c |-> (a [= 2] ##1 b |-> d));
  // Merged results that matched a per-attempt model on random stimulus, with few attempts, are
  // unsupported too; the counts matched were 15, 6, 1, 1, 1 (assertions) and 1, 1, 2, 2 (covers)
  assert property (@(posedge clk) disable iff (dis) a ##1 c |-> (a [= 1] ##1 a |-> (c) [* 2]));
  assert property (@(posedge clk) disable iff (dis) c [= 1] ##1 e |-> (c |-> c ##1 a));
  assert property (@(posedge clk) disable iff (dis) !a ##1 f |=> (f [= 2] ##1 b |=> (a) [* 2]));
  assert property (@(posedge clk) disable iff (dis)
                   f [-> 1] |-> ((b) [* 1:2] ##1 a |-> (!d) [* 2]));
  assert property (@(posedge clk) disable iff (dis) c [-> 2] |=> (c ##1 !c |-> (!c) [* 2]));
  cover property (@(posedge clk) disable iff (dis) !a ##[1:2] b |=> (b ##[1:3] b |-> e [-> 1]));
  cover property (@(posedge clk) d ##[1:2] b |=> (!d ##[1:2] a |=> (!d) [* 2]));
  cover property (@(posedge clk) disable iff (dis) b ##[1:2] b |-> (b ##1 f |-> ##[0:2] c));
  cover property (@(posedge clk) e ##[1:2] c |-> (!b |=> (b) [* 2]));

  // The pass action of a consequent of several match lengths, which the merged automaton would
  // run at each match, where neither attempts nor attempt groups tell its attempts apart
  // (IEEE 1800-2023 16.14.1)
  assert property (@(posedge clk) c ##[1:200] d |-> a ##1 b [*1:2])
    $display("pass");
  else $display("fail");
endmodule
