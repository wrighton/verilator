// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With NONSTD off, $monitor shows the value a variable that never changes had when it ended

module t;
  int changing = 1;

  // verilator lint_off NONSTD
  task automatic monitorArg(input int arg, input string name);
    int other;
    other = arg;  // Writing another variable is fine
    $monitor("%s arg=%0d changing=%0d", name, arg, changing);
    if (other != arg) $stop;
  endtask
  // verilator lint_on NONSTD

  initial begin
    monitorArg(7, "first");
    #1 changing = 2;
    #1 monitorArg(8, "second");
    #1 changing = 3;
    #1 $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
