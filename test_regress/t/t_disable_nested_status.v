// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on
// A disable of what another disable is ending, by a process that the latter let
// run on, returns with all of it ended (IEEE 1800-2023 9.6.2)

module t;
  localparam int KILLED = 4;  // process::KILLED
  int ran = 0;  // Statements run by processes after they were to be ended

  // A task, with an activation of another caller
  process child;
  task automatic job(input int index);
    if (index == 1) begin
      fork
        begin
          child = process::self();
          #50 ++ran;
        end
      join_none
    end
    #50 ++ran;
  endtask
  initial begin
    fork
      job(0);
    join
    `checkd($time, 5);
    disable job;
    `checkd(int'(child.status()), KILLED);
  end
  initial #1 job(1);
  initial #5 disable job;

  // A named block and a named fork, each with a child
  process block_child;
  process fork_child;
  initial begin : main
    #100;
    begin : b
      fork
        begin
          block_child = process::self();
          #50 ++ran;
        end
      join_none
      #50 ++ran;
    end
    `checkd($time, 105);
    disable main.b;
    `checkd(int'(block_child.status()), KILLED);
    #100;
    fork : f
      begin
        fork_child = process::self();
        #50 ++ran;
      end
      #50 ++ran;
    join
    `checkd($time, 210);
    disable main.f;
    `checkd(int'(fork_child.status()), KILLED);
  end
  initial begin
    #105 disable main.b;
    #105 disable main.f;
  end

  initial begin
    #300;
    `checkd(ran, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
