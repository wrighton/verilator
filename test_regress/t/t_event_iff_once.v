// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`ifdef X_INITIAL_EDGE
// With --x-initial-edge, the transition from X to the initial 0 is a negedge, so also a change
`define NEG_EVENTS 4
`define CHANGE_EVENTS 7
`else
`define NEG_EVENTS 3
`define CHANGE_EVENTS 6
`endif

// The 'iff' condition of an event control is evaluated when the event occurs, once
// (IEEE 1800-2023 9.4.2.3). Each condition pops its own queue of 0, 1, 2, ..., so the values
// popped count its evaluations, and an event qualifies when it pops an odd value.
module t;
  typedef int q_t[$];

  function automatic q_t count();
    for (int i = 0; i < 100; ++i) count.push_back(i);
  endfunction

  logic clk = 1'b0;
  event ev;

  q_t qPos = count();
  q_t qNeg = count();
  q_t qEdge = count();
  q_t qChange = count();
  q_t qFf = count();
  q_t qCb = count();
  q_t qWait = count();
  q_t qEv = count();
  int pos = 0;
  int neg = 0;
  int edges = 0;
  int changes = 0;
  int ff = 0;
  int cbs = 0;
  int waits = 0;
  int evs = 0;

  // The conditions are copied to where the events are detected, which warns of their effects
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (qPos.pop_front() % 2 == 1)) pos = pos + 1;
  always @(negedge clk iff (qNeg.pop_front() % 2 == 1)) neg = neg + 1;
  always @(edge clk iff (qEdge.pop_front() % 2 == 1)) edges = edges + 1;
  always @(clk iff (qChange.pop_front() % 2 == 1)) changes = changes + 1;
  always_ff @(posedge clk iff (qFf.pop_front() % 2 == 1)) ff <= ff + 1;
  always @(ev iff (qEv.pop_front() % 2 == 1)) evs = evs + 1;
  clocking cb @(posedge clk iff (qCb.pop_front() % 2 == 1));
  endclocking
  initial
    forever begin
      @(posedge clk iff (qWait.pop_front() % 2 == 1));
      waits = waits + 1;
    end
  // verilator lint_on SIDEEFFECT
  initial
    forever begin
      @(cb);
      cbs = cbs + 1;
    end

  initial begin
    repeat (3) begin
      #1 clk = 1'b1;
      #1;
      ->ev;
      #1 clk = 1'b0;
      #1;
      ->ev;
    end
    #1;
    // Three posedges, three negedges, six changes, six fires; half the values popped are odd
    `checkd(100 - qPos.size(), 3);
    `checkd(100 - qNeg.size(), `NEG_EVENTS);
    `checkd(100 - qEdge.size(), `CHANGE_EVENTS);
    `checkd(100 - qChange.size(), `CHANGE_EVENTS);
    `checkd(100 - qFf.size(), 3);
    `checkd(100 - qCb.size(), 3);
    `checkd(100 - qWait.size(), 3);
    `checkd(100 - qEv.size(), 6);
    `checkd(pos, 1);
    `checkd(neg, `NEG_EVENTS / 2);
    `checkd(edges, `CHANGE_EVENTS / 2);
    `checkd(changes, `CHANGE_EVENTS / 2);
    `checkd(ff, 1);
    `checkd(cbs, 1);
    `checkd(waits, 1);
    `checkd(evs, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
