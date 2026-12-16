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

// A variable written by a blocking assignment in an always procedure, and by a nonblocking
// assignment in another, behaves on a zero-time change of the event expression as an always
// procedure under the same event control with no nonblocking assignment, which is not
// combinational either. (Verilator does not run such a procedure on a glitch that leaves the
// value unchanged, so the values are compared, not set.)
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 1;
  logic b = 1;
  logic q = 0;
  logic v;  // Blocking write, and nonblocking from clocked logic
  logic w;  // Blocking write only, with 'q' read making the procedure not combinational
  int checks = 0;

  always @(b) v = ~b;
  always @(posedge clk) v <= a;
  always @(b) w = ~b ^ q;
  always @(posedge clk) q <= 1'b0;

  task automatic check(logic exp, string what);
    `checkh(v, exp);
    `checkh(w, exp);
    ++checks;
  endtask

  initial begin
    #STEP;
    b = 0;
    #STEP;
    check(1, "blocking");
    b = 1;
    #STEP;
    check(0, "blocking again");
    clk = 1;  // Nonblocking update of 'v'
    w = 1;  // And the same value for 'w'
    #STEP;
    check(1, "nonblocking");
    b = 0;
    b = 1;  // Zero-time change
    #STEP;
    `checkh(v, w);
    ++checks;
    b = 0;
    #STEP;
    check(1, "blocking after the zero-time change");
    `checkd(checks, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
