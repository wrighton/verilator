// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on
// The status() of a process after a fork..join whose processes all ended
// without waiting, so it did not wait either (IEEE 1800-2023 9.7)

module t;
  localparam int RUNNING = 1;  // process::RUNNING
  localparam int WAITING = 2;  // process::WAITING
  localparam int KILLED = 4;  // process::KILLED
  int count = 0;
  bit never = 1'b0;

  function automatic int own_status();
    process p = process::self();
    return int'(p.status());
  endfunction

  // Blocks that a disable may end, so that run in a process of their own
  task automatic with_block();
    begin : b
      fork
        ++count;
      join_none
      if (never) disable b;
    end
    `checkd(own_status(), RUNNING);
  endtask
  task automatic disabled();
    ++count;
  endtask

  process parent;
  process killed;
  initial begin
    parent = process::self();
    fork
      ++count;
    join
    `checkd(own_status(), RUNNING);
    fork
      ++count;
      #1;
    join_any
    `checkd(own_status(), RUNNING);
    fork
      begin
        `checkd(int'(parent.status()), WAITING);
        #1;
        `checkd(int'(parent.status()), WAITING);
      end
    join
    `checkd(own_status(), RUNNING);
    with_block();
    `checkd(own_status(), RUNNING);
    disabled();
    `checkd(own_status(), RUNNING);

    // One that a process it forks ends stays so
    fork
      begin
        killed = process::self();
        fork
          killed.kill();
        join
        #1 $stop;
      end
    join_none
    #2;
    `checkd(int'(killed.status()), KILLED);
    #1;
    `checkd(count, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
  initial #10 if (never) disable disabled;
endmodule
