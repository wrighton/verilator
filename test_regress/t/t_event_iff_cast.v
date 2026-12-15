// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The 'iff' condition of an event control is evaluated only when the event occurs
// (IEEE 1800-2023 9.4.2.3), so a bit-stream cast of a queue to a fixed-size type in it checks
// the queue's size only then (6.24.3), and such a condition does not warn of side effects.
module t;
  typedef int a_t[2];
  typedef logic [63:0] w_t;
  int q[$] = '{3, 2};
  a_t expected = '{3, 2};
  logic clk = 1'b0;
  int ticksCast = 0;
  int ticksStream = 0;
  int ticksCb = 0;
  int ticksWait = 0;

  always @(posedge clk iff (a_t'(q) == expected)) ticksCast = ticksCast + 1;
  always @(posedge clk iff (w_t'({>>{q}}) == 64'h3_0000_0002)) ticksStream = ticksStream + 1;
  clocking cb @(posedge clk iff (a_t'(q) == expected));
  endclocking
  initial
    forever begin
      @(cb);
      ticksCb = ticksCb + 1;
    end
  initial
    forever begin
      @(posedge clk iff (a_t'(q) == expected));
      ticksWait = ticksWait + 1;
    end
  // A cast to a value wider than 64 bits, which still warns
  typedef int a3_t[3];
  int q3[$] = '{3, 2, 1};
  a3_t expected3 = '{3, 2, 1};
  int ticksWide = 0;
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (a3_t'(q3) == expected3)) ticksWide = ticksWide + 1;
  // verilator lint_on SIDEEFFECT
  initial begin
    #1 q3.push_back(7);
    #1 void'(q3.pop_back());
  end

  initial begin
    // The queue has another size between the edges only
    #1 q.push_back(7);
    #1 void'(q.pop_back());
    // The conditions hold at the first and third edges, not at the second
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    #1 q[1] = 5;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    #1 q[1] = 2;
    #1 clk = 1'b1;
    #1;
    `checkd(ticksCast, 2);
    `checkd(ticksStream, 2);
    `checkd(ticksCb, 2);
    `checkd(ticksWait, 2);
    `checkd(ticksWide, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end

`ifdef X_INITIAL_EDGE
  // At the edge --x-initial-edge emulates at time 0 the condition is evaluated as at any other
  // edge, and a clock taking its value without that edge evaluates it only at its first edge
  int qInit[$] = '{3, 2};
  int qNoEdge[$] = '{3, 2, 1};
  logic clkInit = 1'b1;
  logic clkNoEdge = 1'b0;
  int ticksInit = 0;
  int ticksNoEdge = 0;
  always @(posedge clkInit iff (a_t'(qInit) == expected)) ticksInit = ticksInit + 1;
  always @(posedge clkNoEdge iff (a_t'(qNoEdge) == expected)) ticksNoEdge = ticksNoEdge + 1;
  initial begin
    #1 void'(qNoEdge.pop_back());
    #1 clkNoEdge = 1'b1;
    #1;
    `checkd(ticksInit, 1);
    `checkd(ticksNoEdge, 1);
  end
`endif
endmodule
