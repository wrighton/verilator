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

class Cls;
  bit allow = 1'b1;
  bit [64:0] wide = 65'h1_0000_0000_0000_0001;
endclass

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
  q_t qFmt = count();
  int pos = 0;
  int neg = 0;
  int edges = 0;
  int changes = 0;
  int ff = 0;
  int cbs = 0;
  int waits = 0;
  int evs = 0;
  int fmts = 0;

  // Each condition pops a queue to count its evaluations, a side effect, which warns
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (qPos.pop_front() % 2 == 1)) pos = pos + 1;
  always @(negedge clk iff (qNeg.pop_front() % 2 == 1)) neg = neg + 1;
  always @(edge clk iff (qEdge.pop_front() % 2 == 1)) edges = edges + 1;
  always @(clk iff (qChange.pop_front() % 2 == 1)) changes = changes + 1;
  always_ff @(posedge clk iff (qFf.pop_front() % 2 == 1)) ff <= ff + 1;
  always @(ev iff (qEv.pop_front() % 2 == 1)) evs = evs + 1;
  always @(posedge clk iff ($sformatf("%0d", qFmt.pop_front() % 2) == "1")) fmts = fmts + 1;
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

  // A condition also reading through a class handle is still evaluated once, and its
  // operands only as '&&', '||' and '?:' select them (IEEE 1800-2023 11.4.7, 11.4.11)
  Cls h = new;
  Cls hNull = null;
  Cls hq[$];
  Cls hqThen[$];
  Cls hqElse[$];
  Cls hqOne[$];
  Cls hqTwo[$];
  Cls hqAndOne[$];
  Cls hqSelElse[$];
  Cls hqWide[$];
  q_t qAnd = count();
  q_t qOr = count();
  q_t qSel = count();
  q_t qShort = count();
  q_t qEvH = count();
  q_t qWaitH = count();
  q_t qFn = count();
  q_t qSelVar = count();
  bit one = 1'b1;
  int ands = 0;
  int ors = 0;
  int sels = 0;
  int shorts = 0;
  int members = 0;
  int sizeSels = 0;
  int sizeAnds = 0;
  int wides = 0;
  int fns = 0;
  int selVars = 0;
  int evHs = 0;
  int waitHs = 0;
  initial begin
    repeat (10) begin
      hq.push_back(h);
      hqThen.push_back(h);
      hqElse.push_back(h);
      hqTwo.push_back(h);
      hqWide.push_back(h);
      hqSelElse.push_back(h);
    end
    hqOne.push_back(h);
    hqAndOne.push_back(h);
  end
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff ((qAnd.pop_front() % 2 == 1) && h.allow)) ands = ands + 1;
  always @(posedge clk iff ((qOr.pop_front() % 2 == 0) || !h.allow)) ors = ors + 1;
  always @(posedge clk iff ((qSel.pop_front() % 2 == 1) ? hqThen.pop_front().allow
                                                         : hqElse.pop_front().allow))
    sels = sels + 1;
  // Never reads through the null handle, as no value popped is negative
  always @(posedge clk iff ((qShort.pop_front() < 0) && hNull.allow)) shorts = shorts + 1;
  always @(posedge clk iff hq.pop_front().allow) members = members + 1;
  // An operand reads the queue as it is before the pops the condition selects
  always @(posedge clk iff ((hqOne.size() == 1) ? hqOne.pop_front().allow
                                                : hqTwo.pop_front().allow))
    sizeSels = sizeSels + 1;
  always @(posedge clk iff ((qSelVar.pop_front() % 2 == 1) ? one : hqSelElse.pop_front().allow))
    selVars = selVars + 1;
  always @(posedge clk iff ((hqAndOne.size() == 1) && hqAndOne.pop_front().allow))
    sizeAnds = sizeAnds + 1;
  always @(posedge clk iff (hqWide.pop_front().wide + 65'd1 == 65'h1_0000_0000_0000_0002))
    wides = wides + 1;
  always @(ev iff ((qEvH.pop_front() % 2 == 1) && h.allow)) evHs = evHs + 1;
  function automatic bit allowOf(Cls c);
    return c.allow;
  endfunction
  always @(posedge clk iff ((qFn.pop_front() % 2 == 1) && allowOf(h))) fns = fns + 1;
  initial
    forever begin
      @(posedge clk iff ((qWaitH.pop_front() % 2 == 1) && h.allow));
      waitHs = waitHs + 1;
    end
  // verilator lint_on SIDEEFFECT

`ifdef X_INITIAL_EDGE
  // An edge at time 0, which --x-initial-edge also emulates, evaluates its condition once
  logic clkInit = 1'b0;
  initial clkInit = 1'b1;
  q_t qInit = '{1, 0};
  int inits = 0;
  q_t qInitH = '{1, 0};
  int initHs = 0;
  // verilator lint_off SIDEEFFECT
  always @(posedge clkInit iff (qInit.pop_front() == 1)) inits = inits + 1;
  always @(posedge clkInit iff ((qInitH.pop_front() == 1) && h.allow)) initHs = initHs + 1;
  // verilator lint_on SIDEEFFECT
`endif

  // A condition drawing a random value draws only while a process waits, once for each edge: the
  // process draws the values to expect first, from the same seed (IEEE 1800-2023 18.14), then
  // waits from after the first edges
  logic clkRand = 1'b0;
  int randDone = 0;
  initial begin
    automatic int unsigned expected[$];
    automatic int last = -1;
    automatic int nOdd = 0;
    void'($urandom(6));
    repeat (4) expected.push_back($urandom);
    for (int i = 0; i < 3; ++i) begin
      if (expected[i] % 2 == 1) begin
        last = i;
        nOdd = nOdd + 1;
      end
    end
    void'($urandom(6));
    #6;
    repeat (nOdd) @(posedge clkRand iff ($urandom % 2 == 1));
    `checkd($urandom, expected[last+1]);
    randDone = 1;
  end
  initial
    repeat (6) begin
      #1 clkRand = 1'b1;
      #1 clkRand = 1'b0;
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
    `checkd(100 - qFmt.size(), 3);
    `checkd(pos, 1);
    `checkd(neg, `NEG_EVENTS / 2);
    `checkd(edges, `CHANGE_EVENTS / 2);
    `checkd(changes, `CHANGE_EVENTS / 2);
    `checkd(ff, 1);
    `checkd(cbs, 1);
    `checkd(waits, 1);
    `checkd(evs, 3);
    `checkd(fmts, 1);
    `checkd(100 - qAnd.size(), 3);
    `checkd(100 - qOr.size(), 3);
    `checkd(100 - qSel.size(), 3);
    `checkd(100 - qShort.size(), 3);
    `checkd(10 - hq.size(), 3);
    `checkd(10 - hqThen.size(), 1);
    `checkd(10 - hqElse.size(), 2);
    `checkd(hqOne.size(), 0);
    `checkd(10 - hqTwo.size(), 2);
    `checkd(hqAndOne.size(), 0);
    `checkd(100 - qSelVar.size(), 3);
    `checkd(10 - hqSelElse.size(), 2);
    `checkd(10 - hqWide.size(), 3);
    `checkd(100 - qEvH.size(), 6);
    `checkd(100 - qWaitH.size(), 3);
    `checkd(100 - qFn.size(), 3);
    `checkd(ands, 1);
    `checkd(ors, 2);
    `checkd(sels, 3);
    `checkd(shorts, 0);
    `checkd(members, 3);
    `checkd(sizeSels, 3);
    `checkd(sizeAnds, 1);
    `checkd(selVars, 3);
    `checkd(wides, 3);
    `checkd(fns, 1);
    `checkd(evHs, 3);
    `checkd(waitHs, 1);
    `checkd(randDone, 1);
`ifdef X_INITIAL_EDGE
    `checkd(2 - qInit.size(), 1);
    `checkd(inits, 1);
    `checkd(2 - qInitH.size(), 1);
    `checkd(initHs, 1);
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
