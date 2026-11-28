// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An 'always @*' process is resumed by a transition on what it reads, so a later run in the time
// step flushes the pending report of an earlier one (IEEE 1800-2023 16.4.2), but a process
// blocking in a call is not resumed from an event control
class Waiter;
  task automatic pause();
    #7;
  endtask
endclass

module t;
  bit clk;
  bit [1:0] p, q, nxt, flip;
  int reports[9];
  function automatic void report(int idx);
    ++reports[idx];
  endfunction

  // p changes in the Active region and q follows in the NBA region, so each process first runs
  // with p new and q old
  always @(posedge clk) p = nxt;
  always @(posedge clk) q <= nxt ^ flip;

  always @* assert #0 (p == q) else report(0);
  always @* assert final (p == q) else report(1);
  always @(*) assert final (p == q) else report(2);
  always @* begin : blk
    assert final (p == q)
    else report(3);
  end
  // A process waiting on its own event control changes the order the processes run in
  always @(p or q) assert #0 (p == q) else report(4);

  // Test: a process blocking in a mailbox get reports each failing value got in a time step
  mailbox #(int) mb = new;
  initial begin
    mb.put(3);
    mb.put(1);
    mb.put(3);
  end
  always begin
    int v;
    mb.get(v);
    assert #0 (v != 3)
    else report(5);
    assert final (v != 3)
    else report(6);
  end
  // Test: a process blocking in a task waiting for the clock reports at each edge
  task automatic tick();
    @(posedge clk);
  endtask
  always begin
    tick();
    assert #0 (0)
    else report(7);
  end
  // Test: a process blocking in a class method with a delay reports after each delay
  Waiter waiter = new;
  always begin
    waiter.pause();
    assert final (0)
    else report(8);
  end

  task automatic step(bit [1:0] n, bit [1:0] f);
    nxt = n;
    flip = f;
    #2 clk = 1;
    #3 clk = 0;
    #5;
  endtask

  initial begin
    // Every first run fails, every last run passes: nothing is reported
    step(1, 0);
    step(2, 0);
    step(3, 0);
    step(0, 0);
    for (int i = 0; i < 5; ++i) `checkd(reports[i], 0);
    // The last run fails: one report per time step
    step(0, 1);
    step(1, 1);
    for (int i = 0; i < 5; ++i) `checkd(reports[i], 2);
    `checkd(reports[5], 2);
    `checkd(reports[6], 2);
    `checkd(reports[7], 6);
    `checkd(reports[8], 8);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
