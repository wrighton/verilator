// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Depth of the chains of nested forks
  localparam int DEPTH = 200000;

  class Chain;
    static process procs[$];
    static int leaves = 0;
    // Each level records its process if 'keep', forks the next one, then waits if 'live', or
    // finishes
    static task spawn(int depth, bit keep, bit live);
      if (keep) procs.push_back(process::self());
      if (depth > 0) begin
        fork
          spawn(depth - 1, keep, live);
        join_none
        if (live) #1000000;
      end
      else begin
        ++leaves;
        if (live) #1000000;
      end
    endtask
  endclass

  initial begin
    // Test: finished levels kept alive by handles leave their parents, then are dropped leaf to
    // root
    fork
      Chain::spawn(DEPTH, 1, 0);
    join_none
    #1;
    wait fork;
    `checkd(Chain::leaves, 1);
    `checkd(Chain::procs.size(), DEPTH + 1);
    `checkd(Chain::procs[0].status(), process::FINISHED);
    while (Chain::procs.size() > 0) void'(Chain::procs.pop_back());
    // Test: finished levels kept alive only by their children are freed with the deepest one
    Chain::leaves = 0;
    fork
      Chain::spawn(DEPTH, 0, 0);
    join_none
    #1;
    wait fork;
    `checkd(Chain::leaves, 1);
    // Test: a waiting chain of 66 levels is killed by a 'disable fork'
    Chain::leaves = 0;
    fork
      Chain::spawn(65, 1, 1);
    join_none
    #1;
    `checkd(Chain::leaves, 1);
    disable fork;
    `checkd(Chain::procs[0].status(), process::KILLED);
    `checkd(Chain::procs[64].status(), process::KILLED);
    `checkd(Chain::procs[65].status(), process::KILLED);
    while (Chain::procs.size() > 0) void'(Chain::procs.pop_back());
    // Test: waiting levels are all killed by a 'disable fork'
    Chain::leaves = 0;
    fork
      Chain::spawn(DEPTH, 1, 1);
    join_none
    #1;
    `checkd(Chain::leaves, 1);
    `checkd(Chain::procs[DEPTH].status(), process::WAITING);
    disable fork;
    `checkd(Chain::procs[0].status(), process::KILLED);
    `checkd(Chain::procs[DEPTH].status(), process::KILLED);
    while (Chain::procs.size() > 0) void'(Chain::procs.pop_back());
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
