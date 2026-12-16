// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of a weak property pending at the end of simulation holds there, so the negation
// of a weak sequence pending there fails (IEEE 1800-2023 16.12.2, 16.12.3), once for each
// attempt pending, also as an operand of a property 'or' and under an implication. The negation
// of a strong property pending there, which fails there, does not fail, nor does a weak sequence
// not negated. The clock stops after tick 4, with a high from tick 2 on: the attempts of ticks 3
// and 4 are pending at the end, each failure after the last tick printed at it.
module t;
  logic clk = 0;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = cyc >= 2;
  wire g = 1'b0;

  function automatic void fail(int k);
    $write("[%0d] fail %0d\n", $time, k);
  endfunction
  assert property (@(posedge clk) not (a ##1 a ##1 a))
  else fail(0);
  assert property (@(posedge clk) not (a ##[2:3] a))
  else fail(1);
  assert property (@(posedge clk) 1 |-> (not (a ##1 a ##1 a)))
  else fail(2);
  assert property (@(posedge clk) 1 |-> (g or(not (a ##1 a ##1 a))))
  else fail(3);
  assert property (@(posedge clk) a |-> (not (a ##[2:3] a)))
  else fail(4);
  assert property (@(posedge clk) not (a s_until g))
  else fail(5);
  assert property (@(posedge clk) a |-> (a ##1 a ##1 a))
  else fail(6);
  assert property (@(posedge clk) a |-> (a ##1 a ##1 !a))
  else fail(7);
  assert property (@(posedge clk) not (a until g))
  else fail(8);
  // Fails for each attempt pending at the end, as 16.12.3 describes, though no infinite trace
  // fails it; 'not strong (...)' would not
  assert property (@(posedge clk) 1 |-> not (##2 1'b0))
  else fail(9);
  // Also with a local variable of the attempt
  property p_local;
    int v;
    (a,
    v = cyc
    ) |-> not (##1 cyc == v + 1 ##1 a);
  endproperty
  assert property (@(posedge clk) p_local)
  else fail(10);

  initial begin
    repeat (5) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
