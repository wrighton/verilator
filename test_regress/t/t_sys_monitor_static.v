// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  // A $monitor of a static variable of a task shows it at the end of each time step in which it
  // changed, also after the task returns
  task static tm();
    int v;
    v = 5;
    $monitor("[%0t] tm v=%0d", $time, v);
    v = 6;
  endtask
  // The same in a function
  function static int fm();
    int d;
    d = 3;
    $monitor("[%0t] fm d=%0d", $time, d);
    d = 4;
    return d;
  endfunction
  // A static variable of a task named by a hierarchical name
  task static ts();
    int w;
    w = 3;
    #1 w = 4;
  endtask

  initial begin
    tm();
    #1 tm.v = 9;
    #1 tm.v = 9;
    #1 tm.v = 10;
    #1 if (fm() != 4) $stop;
    #1 fm.d = 7;
    #1 $monitor("[%0t] ts w=%0d", $time, ts.w);
    ts();
    #3 $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
