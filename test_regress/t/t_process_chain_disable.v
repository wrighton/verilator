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
  // 'disable fork' kills a deep chain of waiting processes
  localparam int N = 40000;

  class Chain;
    static process procs[$];
    static int finished;
    // Each level records its process, forks the next level and waits
    static task spawn(int depth);
      procs.push_back(process::self());
      if (depth > 0) begin
        fork
          spawn(depth - 1);
        join_none
      end
      #1000;
      finished++;
    endtask
  endclass

  initial begin
    fork
      Chain::spawn(N);
    join_none
    #1;
    `checkd(Chain::procs.size(), N + 1);
    `checkd(Chain::procs[N].status(), process::WAITING);
    disable fork;
    `checkd(Chain::procs[0].status(), process::KILLED);
    `checkd(Chain::procs[N].status(), process::KILLED);
    #2000;
    `checkd(Chain::finished, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
