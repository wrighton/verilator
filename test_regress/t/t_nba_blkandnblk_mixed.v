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
// assignment in another, updated in IEEE 1800-2023 order: the blocking write when its event
// control triggers (4.9.3, 9.4.2), the nonblocking update later, in the NBA region (4.9.4).
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic b_list;  // Blocking write
  logic [1:0] b_bits;  // Blocking write of both bits, nonblocking of one
  logic [7:0] tmp = 0;  // Blocking write, then read, in a procedure not sensitive to it
  logic [7:0] y = 0;
  int checks = 0;

  // The nonblocking assignment first in source order for one of them
  always @(posedge clk) b_bits[1] <= d;
  always @(a) b_list = a;
  always @(a) b_bits = {a, a};
  always @(a) begin
    tmp = {7'd0, a} + 8'd1;
    y = tmp;
  end
  always @(posedge clk) b_list <= d;
  always @(posedge clk) tmp <= 8'h80;

  task automatic check(logic list, logic [1:0] bits, logic [7:0] t, logic [7:0] u, string what);
    `checkh(b_list, list);
    `checkh(b_bits, bits);
    `checkh(tmp, t);
    `checkh(y, u);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;  // Blocking writes
    #STEP;
    check(1, 2'b11, 8'h02, 8'h02, "blocking");
    d = 0;
    clk = 1;  // Nonblocking updates, not running the procedures again
    #STEP;
    check(0, 2'b01, 8'h80, 8'h02, "nonblocking after blocking");
    clk = 0;
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, 2'b01, 8'h80, 8'h02, "no blocking write without an event");
    d = 1;
    a = 0;  // Blocking writes in the active region
    clk = 1;  // Nonblocking updates later in the same time step
    #STEP;
    check(1, 2'b10, 8'h80, 8'h01, "nonblocking after blocking in one time step");
    clk = 0;
    a = 1;
    #STEP;
    check(1, 2'b11, 8'h02, 8'h02, "blocking after nonblocking");
    a = 0;
    #STEP;
    check(0, 2'b00, 8'h01, 8'h01, "blocking again");
    `checkd(checks, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
