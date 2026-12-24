// DESCRIPTION: Verilator: Verilog Test module
//
// $monitor and $strobe of the arguments and results of static tasks and functions, named by
// hierarchical names, show their values at the end of the time step (IEEE 1800-2023 13.3.1,
// 21.2.2, 21.2.3)
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  task static ta(input int a, output int b);
    b = a * 2;
  endtask
  task static tb(input int a);
  endtask
  function static int fa(input int a);
    fa = a + 1;
  endfunction

  task automatic watch();
    $monitor("[%0t] watch ta a=%0d", $time, ta.a);
  endtask

  class Cls;
    task watch();
      $monitor("[%0t] class ta a=%0d b=%0d", $time, ta.a, ta.b);
    endtask
  endclass

  int x;
  Cls c = new;

  initial begin
    // Called after the $monitor, then again with other and with the same values
    $monitor("[%0t] ta a=%0d b=%0d", $time, ta.a, ta.b);
    ta(5, x);
    #1 ta(6, x);
    #1 ta(6, x);
    // The result and argument of a function
    #1 $monitor("[%0t] fa a=%0d fa=%0d", $time, fa.a, fa.fa);
    x = fa(3);
    #1 x = fa(4);
    // Arguments of the same name
    #1 $monitor("[%0t] ta a=%0d tb a=%0d", $time, ta.a, tb.a);
    tb(7);
    #1 tb(8);
    // From an automatic task
    #1 watch();
    #1 ta(9, x);
    // From a class method
    #1 c.watch();
    #1 ta(10, x);
    #1 $monitoroff;
    $strobe("[%0t] strobe ta a=%0d b=%0d", $time, ta.a, ta.b);
    ta(11, x);
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
