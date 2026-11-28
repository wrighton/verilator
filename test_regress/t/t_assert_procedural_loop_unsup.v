// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
  input clk,
  input rst_n
);
  logic a, b, c, en, x;

  // In a loop: properties not lowered exactly with one state for all attempts
  always @(posedge clk) begin
    for (int i = 0; i < 1; i++) begin
      // A consequent of several ticks
      assert property (a |=> c [* 2]);
      assert property (a |-> b [* 3]);
      assert property (a [* 2] |-> b [* 2]);
      assert property (a |-> (b [* 2] |-> c));
      assert property (a |=> c [* 2] |=> b);
      assert property (if (b) (a |=> c));
      assert property (a |-> not (c [* 2]));
      assert property (a |-> not (b until c));
      assert property (a |-> b s_until c);
      assert property (a |=> b s_until_with c);
      assert property (a [* 2] |-> b until c);
      assert property (a [* 2] |-> b until_with c);
      assert property (disable iff (b) a |=> c [* 2]);
      // An implication under an odd number of negations
      assert property (not (a |=> c));
      assert property (not (a [* 2] |-> b));
      assert property (not (a |-> b [* 2]));
      assert property (not (not (not (a |=> c))));
      // A repetition as the property, under an even number of negations
      assert property (c [* 2]);
      assert property (c [* 3]);
      assert property (not (not (c [* 2])));
      // A ranged repetition
      assert property (a [* 1:2] |-> b);
      assert property (a |=> c [* 1:2]);
      assert property (c [* 1:2]);
      assert property (c [* 1:1]);
      assert property (a |-> b [* 1:1]);
      // Sequence and property operators
      assert property (a |-> (b or c));
      assert property (a |=> (b and c));
      assert property ((a |-> b) and (a |=> c));
      assert property ((a |-> b) or (a |=> c));
      assert property (a |-> (b intersect c));
      assert property (a |-> (b within c));
      assert property (a |=> (b throughout c [* 2]));
      assert property (a |-> always [0:1] b);
      assert property (if (b) (a |=> c) else (a |-> c));
      assert property (accept_on (b) a |=> c);
      assert property (sync_reject_on (b) a |=> c);
    end
  end
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) begin
      assert property (a |-> b [* 2]);
      assert property (a |-> b [* 1:2]);
    end
  end

  // In a procedure with several events, and in one with no inferred clock
  always @(posedge clk or negedge rst_n) begin
    x <= rst_n;
    assert property (a |=> c [* 2]);
    assert property (not (a |=> c));
    assert property (c [* 2]);
    assert property (a |-> (b or c));
  end
  always @(posedge clk) begin
    x <= clk;
    assert property (a |=> c [* 2]);
    assert property (not (a |=> c));
    assert property (c [* 2]);
    assert property (a |-> (b or c));
  end

  // Under a condition, as any multi-cycle procedural assertion
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) begin
      if (en) assert property (a |=> c [* 2]);
    end
  end

endmodule
