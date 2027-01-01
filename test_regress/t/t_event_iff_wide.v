// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The 'iff' condition of an event control is evaluated only when its event occurs
// (IEEE 1800-2023 9.4.2.3), also when it has wide operands. Each condition pops its own queue,
// so the size of the queue counts its evaluations.
module t;
  typedef int q_t[$];

  function automatic q_t count();
    for (int i = 1; i <= 100; ++i) count.push_back(i);
  endfunction

  logic clk = 1'b0;
  int other = 0;
  bit [65:0] big = 66'h2_0000_0000_0000_0001;

  bit sel = 1'b0;
  q_t qAlways = count();
  q_t qWait = count();
  q_t qOr = count();
  q_t qAnd = count();
  int fires = 0;
  int waits = 0;
  int firesOr = 0;
  int firesAnd = 0;
  int others = 0;

  class Cls;
    int q[$] = '{1, 2, 3};
  endclass
  Cls h;  // Null until after the first edge of the clock
  int firesNull = 0;

  q_t qThen = count();
  q_t qElse = count();
  q_t qAndThen = count();
  q_t qAndElse = count();
  q_t qThenAnd = count();
  q_t qElseAnd = count();
  int firesCond = 0;
  int firesAndCond = 0;
  int firesCondAnd = 0;

  q_t qGuard = count();
  q_t qGuardImpure = count();
  q_t qGuardCond = count();
  q_t qRight = count();
  int firesGuard = 0;
  int firesGuardImpure = 0;
  int firesGuardCond = 0;

  // A position of more than 64 bits
  bit [31:0] value = 32'h0c648319;
  longint factor = 0;
  int top = 7;
  bit [4:0] part;

  // Conditions with side effects warn
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (big + 66'(qAlways.pop_front()) > 66'd0)) ++fires;
  initial
    forever begin
      @(posedge clk iff (big + 66'(qWait.pop_front()) > 66'd0));
      ++waits;
    end
  always @(posedge clk iff (sel || big + 66'(qOr.pop_front()) > 66'd0)) ++firesOr;
  always @(posedge clk iff (sel && big + 66'(qAnd.pop_front()) > 66'd0)) ++firesAnd;
  always @(posedge clk iff (h != null ? (sel && h.q.pop_front() > 0) : sel)) ++firesNull;
  // Only the arm of ?: selected, also inside && and with && inside
  always @(posedge clk iff (sel ? big + 66'(qThen.pop_front()) > 66'd0
                                : big + 66'(qElse.pop_front()) > 66'd0)) ++firesCond;
  always @(posedge clk iff (sel && (h != null ? big + 66'(qAndThen.pop_front()) > 66'd0
                                              : big + 66'(qAndElse.pop_front()) > 66'd0)))
    ++firesAndCond;
  always @(posedge clk iff (h != null ? (sel && big + 66'(qThenAnd.pop_front()) > 66'd0)
                                      : (sel && big + 66'(qElseAnd.pop_front()) > 66'd0)))
    ++firesCondAnd;
  // A wide part of an operand, also without side effects, reads what its guard changed
  always @(posedge clk iff (qGuard.pop_front() > 0
                            && big + 66'(qGuard.size()) == big + 66'(99 - firesGuard)))
    ++firesGuard;
  always @(posedge clk iff (qGuardImpure.pop_front() > 0
                            && (big + 66'(qGuardImpure.size()) == big + 66'(99 - firesGuardImpure)
                                & qRight.pop_front() > 0)))
    ++firesGuardImpure;
  always @(posedge clk iff (qGuardCond.pop_front() > 0
                            ? big + 66'(qGuardCond.size()) == big + 66'(99 - firesGuardCond)
                            : 1'b0))
    ++firesGuardCond;
  // verilator lint_on SIDEEFFECT
  always @(other) ++others;

  initial begin
    // Activity without an edge of the clock
    repeat (20) #1 ++other;
    #1;
    `checkd(others, 20);
    `checkd(qAlways.size(), 100);
    `checkd(qWait.size(), 100);
    `checkd(qOr.size(), 100);
    `checkd(qAnd.size(), 100);
    `checkd(qThen.size(), 100);
    `checkd(qElse.size(), 100);
    `checkd(qAndThen.size(), 100);
    `checkd(qAndElse.size(), 100);
    `checkd(qThenAnd.size(), 100);
    `checkd(qElseAnd.size(), 100);
    `checkd(qGuard.size(), 100);
    `checkd(qGuardImpure.size(), 100);
    `checkd(qGuardCond.size(), 100);
    // The clock rises with sel = 1, 0, 1
    repeat (3) begin
      #1 sel = !sel;
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      if (h == null) h = new;
      #1 ++other;
    end
    #1;
    `checkd(fires, 3);
    `checkd(waits, 3);
    `checkd(qAlways.size(), 97);
    `checkd(qWait.size(), 97);
    `checkd(firesOr, 3);
    `checkd(qOr.size(), 99);
    `checkd(firesAnd, 2);
    `checkd(qAnd.size(), 98);
    `checkd(firesNull, 2);
    `checkd(h.q.size(), 2);
    `checkd(firesCond, 3);
    `checkd(qThen.size(), 98);
    `checkd(qElse.size(), 99);
    `checkd(firesAndCond, 2);
    `checkd(qAndThen.size(), 99);
    `checkd(qAndElse.size(), 99);
    `checkd(firesCondAnd, 2);
    `checkd(qThenAnd.size(), 99);
    `checkd(qElseAnd.size(), 99);
    `checkd(firesGuard, 3);
    `checkd(firesGuardImpure, 3);
    `checkd(qRight.size(), 97);
    `checkd(firesGuardCond, 3);
    // The check of the range saves the position, which the read of the bits in range uses
    part = value[value[top -: 11] * factor -: 5];
    `checkd(part, 16);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
