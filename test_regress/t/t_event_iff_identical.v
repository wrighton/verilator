// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each event control evaluates its own 'iff' condition when its event occurs (IEEE 1800-2023
// 9.4.2.3), also if another one, or another item of its list, is written the same. Each condition
// pops a queue of ones and zeros in turn, so the values popped count the evaluations, and half of
// these qualify.

package Pkg;
  int shared[$];
endpackage

module Sub (
    input bit clk
);
  int woken = 0;
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (Pkg::shared.pop_front() == 1)) ++woken;
  // verilator lint_on SIDEEFFECT
endmodule

// Assertions with a clock written as that of the default clocking share its evaluations
module Default (
    input bit clk
);
  int clocks[$];
  int delayed = 0;
  int single = 0;
  int implied = 0;
  int clocked = 0;
  int after2[$];
  int afterWoken = 0;
  // verilator lint_off SIDEEFFECT
  default clocking cbDefault @(posedge clk iff (clocks.pop_front() == 1));
  endclocking
  sequence seqClocked;
    @(posedge clk iff (clocks.pop_front() == 1)) 1;
  endsequence
  // Event controls after it are still evaluated each
  always @(posedge clk iff (after2.pop_front() == 1)) ++afterWoken;
  always @(posedge clk iff (after2.pop_front() == 1)) ++afterWoken;
  // verilator lint_on SIDEEFFECT
  always @(cbDefault) ++clocked;
  assert property (seqClocked ##1 seqClocked) ++delayed;
  assert property (seqClocked) ++single;
  assert property (seqClocked |=> seqClocked) ++implied;
endmodule

// So does the event of a global clocking
module Global (
    input bit clk
);
  int clocks[$];
  int passed = 0;
  int clocked = 0;
  // verilator lint_off SIDEEFFECT
  global clocking cbGlobal @(posedge clk iff (clocks.pop_front() == 1));
  endclocking
  assert property (@(posedge clk iff (clocks.pop_front() == 1)) 1) ++passed;
  // verilator lint_on SIDEEFFECT
  always @(cbGlobal) ++clocked;
endmodule

// A clock written as only the first event of the default clocking is another one, but shares the
// evaluation of that event
module Prefix (
    input bit clk
);
  int clocks[$];
  int both = 0;
  int first = 0;
  // verilator lint_off SIDEEFFECT
  default clocking @(posedge clk iff (clocks.pop_front() == 1) or
                     negedge clk iff (clocks.pop_front() == 1));
  endclocking
  assert property (1) ++both;
  assert property (@(posedge clk iff (clocks.pop_front() == 1)) 1) ++first;
  // verilator lint_on SIDEEFFECT
endmodule

// Also in a generate block
module GenDefault (
    input bit clk
);
  int passed = 0;
  if (1) begin : gen
    int clocks[$];
    // verilator lint_off SIDEEFFECT
    default clocking @(posedge clk iff (clocks.pop_front() == 1));
    endclocking
    sequence seqClocked;
      @(posedge clk iff (clocks.pop_front() == 1)) 1;
    endsequence
    // verilator lint_on SIDEEFFECT
    assert property (1 |=> seqClocked) ++passed;
  end
endmodule

// The clock inferred from an 'always' may be written as that of the default clocking
module Inferred (
    input bit clk
);
  int clocks[$];
  int passed = 0;
  int woken = 0;
  // verilator lint_off SIDEEFFECT
  default clocking @(posedge clk iff (clocks.pop_front() == 1));
  endclocking
  always @(posedge clk iff (clocks.pop_front() == 1)) begin
    assert property (1) ++passed;
    #0 ++woken;
  end
  // verilator lint_on SIDEEFFECT
endmodule

module t;
  bit clk = 0;
  event ev;
  bit value = 0;
  int always2[$];
  int event2[$];
  int generated[$];
  int items2[$];
  int clockedItems[$];
  int array2[$];
  int sampled[$];
  int inTurn[$];
  int assigned[$];
  int clocked[$];
  int asserted[$];
  int alwaysWoken = 0;
  int eventWoken = 0;
  int genWoken[4];
  int arrayWoken[2];
  int arrayWritten[2];
  int itemsWoken = 0;
  int clockedItemsWoken = 0;
  int inTurnWoken = 0;
  int nonBlocking = 0;
  int clockedWoken = 0;
  int clockedValue = 0;
  int clockedWaits = 0;
  int passed = 0;
  int sampledPassed = 0;
  int sampledFailed = 0;
  int sampledCovered = 0;

  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (always2.pop_front() == 1)) ++alwaysWoken;
  always @(posedge clk iff (always2.pop_front() == 1)) ++alwaysWoken;

  for (genvar i = 0; i < 4; ++i) begin : gen
    always @(posedge clk iff (generated.pop_front() == 1)) ++genWoken[i];
  end

  // Both assign non-blocking to one array
  for (genvar i = 0; i < 2; ++i) begin : genArray
    always @(posedge clk iff (array2.pop_front() == 1)) begin
      ++arrayWoken[i];
      arrayWritten[i] <= arrayWritten[i] + 1;
    end
  end

  // An item popping a one makes the control qualify once, whatever the other pops
  always @(posedge clk iff (items2.pop_front() == 1),
           posedge clk iff (items2.pop_front() == 1)) begin
    ++itemsWoken;
  end
  clocking cbItems @(posedge clk iff (clockedItems.pop_front() == 1) or
                     posedge clk iff (clockedItems.pop_front() == 1));
    input value;
  endclocking
  always @(ev iff (event2.pop_front() == 1)) ++eventWoken;
  always @(ev iff (event2.pop_front() == 1)) ++eventWoken;
  always @(cbItems) if (cbItems.value) ++clockedItemsWoken;

  // One event control is evaluated once, also if it is made into several blocks
  always @(posedge clk iff (assigned.pop_front() == 1)) nonBlocking <= nonBlocking + 1;

  clocking cb @(posedge clk iff (clocked.pop_front() == 1));
    input value;
  endclocking
  always @(cb) begin
    ++clockedWoken;
    if (cb.value) ++clockedValue;
  end
  initial begin
    forever begin
      @(cb);
      ++clockedWaits;
    end
  end

  assert property (@(posedge clk iff (asserted.pop_front() == 1)) 1 |-> ##1 1) ++passed;

  // Also a sampled value function in a property used twice
  property propSampled;
    @(posedge clk) $changed(value, @(posedge clk iff (sampled.pop_front() == 1)));
  endproperty
  assert property (propSampled) ++sampledPassed;
  else ++sampledFailed;
  cover property (propSampled) ++sampledCovered;

  // And only while its process waits on it
  initial begin
    forever begin
      @(posedge clk iff (inTurn.pop_front() == 1));
      ++inTurnWoken;
      @(posedge clk iff (inTurn.pop_front() == 1));
      ++inTurnWoken;
    end
  end
  // verilator lint_on SIDEEFFECT

  Sub sub0 (.clk);
  Sub sub1 (.clk);
  Default defaultClock (.clk);
  Global globalClock (.clk);
  Prefix prefixClock (.clk);
  GenDefault genDefault (.clk);
  Inferred inferredClock (.clk);

  initial begin
    repeat (50) begin
      always2 = {always2, 1, 0};
      event2 = {event2, 1, 0};
      generated = {generated, 1, 0};
      items2 = {items2, 1, 0};
      clockedItems = {clockedItems, 1, 0};
      array2 = {array2, 1, 0, 0, 1};
      sampled = {sampled, 1, 0};
      defaultClock.clocks = {defaultClock.clocks, 1, 0};
      defaultClock.after2 = {defaultClock.after2, 1, 0};
      globalClock.clocks = {globalClock.clocks, 1, 0};
      prefixClock.clocks = {prefixClock.clocks, 1, 1};
      genDefault.gen.clocks = {genDefault.gen.clocks, 1, 0};
      inferredClock.clocks = {inferredClock.clocks, 1, 1};
      inTurn = {inTurn, 1, 0};
      assigned = {assigned, 1, 0};
      clocked = {clocked, 1, 0};
      asserted = {asserted, 1, 0};
      Pkg::shared = {Pkg::shared, 1, 0};
    end
    #1;
    repeat (8) begin
      value = 1;
      #1 clk = 1;
      ->ev;
      #1 clk = 0;
    end
    #1;
    `checkd(100 - always2.size(), 16);
    `checkd(alwaysWoken, 8);
    `checkd(100 - event2.size(), 16);
    `checkd(eventWoken, 8);
    `checkd(100 - generated.size(), 32);
    `checkd(genWoken.sum(), 16);
    `checkd(200 - array2.size(), 16);
    `checkd(arrayWoken[0] + arrayWoken[1], 8);
    `checkd(arrayWritten[0], arrayWoken[0]);
    `checkd(arrayWritten[1], arrayWoken[1]);
    `checkd(100 - items2.size(), 16);
    `checkd(itemsWoken, 8);
    `checkd(100 - clockedItems.size(), 16);
    `checkd(clockedItemsWoken, 8);
    `checkd(100 - Pkg::shared.size(), 16);
    `checkd(sub0.woken + sub1.woken, 8);
    `checkd(100 - assigned.size(), 8);
    `checkd(nonBlocking, 4);
    `checkd(100 - clocked.size(), 8);
    `checkd(clockedWoken, 4);
    `checkd(clockedValue, 4);
    `checkd(clockedWaits, 4);
    `checkd(100 - asserted.size(), 8);
    `checkd(passed, 3);
    `checkd(100 - sampled.size(), 8);
    `checkd(sampledPassed + sampledFailed, 8);
    `checkd(sampledCovered, sampledPassed);
    `checkd(100 - defaultClock.clocks.size(), 8);
    `checkd(defaultClock.single, 4);
    `checkd(defaultClock.clocked, 4);
    `checkd(100 - defaultClock.after2.size(), 16);
    `checkd(defaultClock.afterWoken, 8);
    `checkd(100 - globalClock.clocks.size(), 8);
    `checkd(globalClock.passed, 4);
    `checkd(globalClock.clocked, 4);
    `checkd(prefixClock.both, 16);
    `checkd(prefixClock.first, 8);
    `checkd(defaultClock.delayed, 3);
    `checkd(defaultClock.implied, 3);
    `checkd(100 - genDefault.gen.clocks.size(), 8);
    `checkd(genDefault.passed, 3);
    `checkd(inferredClock.passed, 8);
    `checkd(inferredClock.woken, 8);
    `checkd(100 - inTurn.size(), 8);
    `checkd(inTurnWoken, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
