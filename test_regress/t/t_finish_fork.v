// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A process waiting for a fork whose branch ends in a task's $finish does not go on
module t;
  task run_test();
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
    #1 $stop;
  endtask

  initial begin
    fork
      run_test();
      #1000;
    join_any
    $write("%%Error: timeout\n");
    $stop;
  end

  initial begin
    fork
      begin
        fork
          run_test();
        join
        $stop;
      end
    join
    $stop;
  end
endmodule
