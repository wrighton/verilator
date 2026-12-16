// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by a blocking and a nonblocking assignment in the same clocked procedure
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic v;
  int checks = 0;

  always @(posedge clk) begin
    v = a;
    v <= d;
  end

  task automatic check(logic exp, string what);
    if (v !== exp) $fatal(1, "%s: got %b, expected %b", what, v, exp);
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
