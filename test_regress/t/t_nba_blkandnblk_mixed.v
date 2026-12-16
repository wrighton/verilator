// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by a blocking assignment in an always procedure, and by a nonblocking
// assignment in another, updated in IEEE 1800-2023 order: the blocking write when its event
// control triggers (4.9.3, 9.4.2), the nonblocking update later, in the NBA region (4.9.4).
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic b_list;  // Blocking write under an explicit event control
  logic b_star;  // Blocking write under an implicit event control
  logic [1:0] b_bits;  // Blocking write of both bits, nonblocking of one
  int checks = 0;

  // The nonblocking assignment first in source order for one of them
  always @(posedge clk) b_star <= d;
  always @(a) b_list = a;
  always @* b_star = a;
  always @(a) b_bits = {a, a};
  always @(posedge clk) b_list <= d;
  always @(posedge clk) b_bits[1] <= d;

  task automatic check(logic list, logic star, logic [1:0] bits, string what);
    if (b_list !== list || b_star !== star || b_bits !== bits) begin
      $fatal(1, "%s: got %b %b %b, expected %b %b %b", what, b_list, b_star, b_bits, list, star,
             bits);
    end
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;  // Blocking writes
    #STEP;
    check(1, 1, 2'b11, "blocking");
    d = 0;
    clk = 1;  // Nonblocking updates
    #STEP;
    check(0, 0, 2'b01, "nonblocking after blocking");
    clk = 0;
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, 0, 2'b01, "no blocking write without an event");
    d = 1;
    a = 0;  // Blocking writes in the active region
    clk = 1;  // Nonblocking updates later in the same time step
    #STEP;
    check(1, 1, 2'b10, "nonblocking after blocking in one time step");
    clk = 0;
    a = 1;
    #STEP;
    check(1, 1, 2'b11, "blocking after nonblocking");
    a = 0;
    #STEP;
    check(0, 0, 2'b00, "blocking again");
    if (checks != 6) $fatal(1, "checks=%0d", checks);
    $info("PASSED");
  end
endmodule
