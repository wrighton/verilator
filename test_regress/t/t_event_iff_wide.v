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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
