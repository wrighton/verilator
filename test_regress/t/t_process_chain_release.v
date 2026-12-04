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
  // Dropping the handles of a deep chain of finished processes from the root first releases the
  // whole chain at once
  localparam int N = 100000;

  class Chain;
    static process procs[$];
    // Each level records its process, forks the next level and finishes
    static task spawn(int depth);
      procs.push_back(process::self());
      if (depth > 0) begin
        fork
          spawn(depth - 1);
        join_none
      end
    endtask
  endclass

  initial begin
    repeat (2) begin
      fork
        Chain::spawn(N);
      join_none
      #1;
      `checkd(Chain::procs.size(), N + 1);
      `checkd(Chain::procs[0].status(), process::FINISHED);
      `checkd(Chain::procs[N].status(), process::FINISHED);
      while (Chain::procs.size() > 0) void'(Chain::procs.pop_front());
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
