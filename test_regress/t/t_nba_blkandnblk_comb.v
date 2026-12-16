// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Always procedures still made combinational: one writing an element whose index is constant
// only once a function is inlined, disjoint from the element a nonblocking assignment
// updates, and one writing what a nonblocking assignment in combinational logic, which is
// made blocking, writes
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic arr[2];
  logic x;
  int checks = 0;

  function automatic void setel(int k, logic v);
    arr[k] = v;
  endfunction
  always @(a) setel(0, a);
  always @(posedge clk) arr[1] <= d;

  always @* x <= a;
  always @(a) x = a;

  task automatic check(logic a0, logic a1, string what);
    if (arr[0] !== a0 || arr[1] !== a1 || x !== a0) begin
      $fatal(1, "%s: got %b%b %b, expected %b%b %b", what, arr[1], arr[0], x, a1, a0, a0);
    end
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    clk = 1;
    #STEP;
    check(1, 0, "both");
    clk = 0;
    d = 1;
    #STEP;
    clk = 1;
    #STEP;
    check(1, 1, "nonblocking");
    clk = 0;
    a = 0;
    #STEP;
    check(0, 1, "blocking");
    if (checks != 3) $fatal(1, "checks=%0d", checks);
    $info("PASSED");
  end
endmodule
