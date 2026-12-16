// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// At the end of simulation, a weak property pending holds, so a negation of it fails, once for
// each attempt pending (IEEE 1800-2023 16.12.3); but a negation of a weak sequence pending there
// does not fail (the fork rule of 2026-11-28, departing from Annex F.5.3), the same as 'not strong
// (...)', which 16.12.3 advises, also as an operand of a property 'or' or an implication. A
// negation of a strong property pending there, which fails there, does not fail, nor does a weak
// property not negated. The clock stops after tick 4, with a high from tick 2 on: the attempts of
// ticks 3 and 4 are pending at the end, each failure after the last tick printed at it.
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
  // A negation of a property, as an implication, fails for its attempts pending
  assert property (@(posedge clk) not (a |-> ##2 a))
  else fail(9);
  property p_local;
    int v;
    not ((a, v = cyc) |-> ##1 cyc == v + 1 ##1 a);
  endproperty
  assert property (@(posedge clk) p_local)
  else fail(10);
  assert property (@(posedge clk) not (a |-> not (a ##1 a ##1 a)))
  else fail(11);
  // A negation of a sequence does not, also of one that cannot match
  assert property (@(posedge clk) 1 |-> not (##2 1'b0))
  else fail(12);
  assert property (@(posedge clk) a [-> 1:2] |-> not (a ##1 a ##1 a))
  else fail(13);
  assert property (@(posedge clk) not (a ##[1:$] cyc < 0))
  else fail(14);
  // A negation of a property of an until and a sequence fails, but not one of a followed-by,
  // which fails there (16.12.9), nor of an attempt a reject_on between the last tick and the
  // end aborts (16.12.14)
  assert property (@(posedge clk) a [-> 1:2] |-> not ((a until g) and (a ##1 g)))
  else fail(15);
  assert property (@(posedge clk) not (a #-# a))
  else fail(16);
  logic abort = 0;
  // verilator lint_off ASYNCABORT
  assert property (@(posedge clk) not (reject_on (abort) (a |-> ##2 a)))
  else fail(17);
  // verilator lint_on ASYNCABORT

  initial begin
    repeat (5) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    // After the last tick
    abort = 1;
    #1 abort = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
