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
  task automatic put(output int y);
    y = 9;
  endtask

  // test a static argument passed as an output argument
  task t1(inout int x);
    #1 x = x + 1;
  endtask
  initial begin
    int y;
    y = 3;
    t1(y);
    `checkd(y, 4);
    put(t1.x);
    `checkd(t1.x, 9);
  end

  // test a static argument with a default value
  int d;
  task t2(inout int x = d);
    #1 x = x + 1;
  endtask
  initial begin
    int y;
    y = 6;
    t2(y);
    `checkd(y, 7);
    t2();
    `checkd(t2.x, 1);
    put(t2.x);
    `checkd(t2.x, 9);
  end

  initial begin
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
