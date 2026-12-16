// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by combinational logic in a part no nonblocking assignment updates, and
// by a blocking assignment in an always procedure in the part a nonblocking assignment from
// another process updates: the procedure is still kept from being combinational, and the
// nonblocking update in the same time step comes last (IEEE 1800-2023 4.9.3, 4.9.4)
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic c = 0;
  logic d = 0;
  logic [1:0] v;
  int checks = 0;

  always @* v[0] = c;
  always @(a) v[1] = a;
  always @(posedge clk) v[1] <= d;

  task automatic check(logic [1:0] exp, string what);
    if (v !== exp) $fatal(1, "%s: got %b, expected %b", what, v, exp);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    c = 1;
    #STEP;
    check(2'b11, "blocking");
    a = 0;  // Blocking write in the active region
    d = 1;
    clk = 1;  // Nonblocking update later in the same time step
    #STEP;
    check(2'b11, "nonblocking after blocking in one time step");
    clk = 0;
    c = 0;
    #STEP;
    check(2'b10, "combinational");
    if (checks != 3) $fatal(1, "checks=%0d", checks);
    $info("PASSED");
  end
endmodule
