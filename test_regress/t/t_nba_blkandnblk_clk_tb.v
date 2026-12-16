// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// A variable written by a blocking assignment in clocked logic, and by a nonblocking assignment
// from an initial process in the same time step: the nonblocking update comes last, in the NBA
// region (IEEE 1800-2023 4.9.3, 4.9.4).
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [1:0] a = 0;
  logic [1:0] v;
  int checks = 0;

  always @(posedge clk) v = a;

  task automatic check(logic [1:0] exp, string what);
    `checkh(v, exp);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 2'b01;
    clk = 1;  // Blocking write
    #STEP;
    check(2'b01, "blocking");
    clk = 0;
    #STEP;
    a = 2'b01;
    clk = 1;  // Blocking write in the active region
    v <= 2'b10;  // Nonblocking update later in the same time step
    #STEP;
    check(2'b10, "nonblocking after blocking in one time step");
    `checkd(checks, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
