// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by a blocking and a nonblocking assignment in the same clocked procedure,
// and in a task, whose nonblocking assignment is not of what a calling 'always_ff' writes
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic v;
  logic w;
  int checks = 0;

  always @(posedge clk) begin
    v = a;
    v <= d;
  end

  task automatic put_w(logic x);
    w <= x;
  endtask
  always_ff @(posedge clk) put_w(d);

  task automatic check(logic exp, string what);
    if (v !== exp || w !== exp) $fatal(1, "%s: got %b %b, expected %b", what, v, w, exp);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    d = 0;
    clk = 1;
    #STEP;
    check(0, "nonblocking after blocking");
    clk = 0;
    d = 1;
    #STEP;
    clk = 1;
    #STEP;
    check(1, "nonblocking again");
    if (checks != 2) $fatal(1, "checks=%0d", checks);
    $info("PASSED");
  end
endmodule
