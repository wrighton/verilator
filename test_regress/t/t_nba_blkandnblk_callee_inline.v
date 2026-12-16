// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
// A variable written by a blocking assignment in a function inlined into clocked logic, and by
// a nonblocking assignment in another process in the same time step: the write is ordered
// before the commit of the nonblocking update, as a direct write is, so the nonblocking value
// is the one left (IEEE 1800-2023 4.9.3, 4.9.4), and the procedure reads its own write
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 8'h22;
  logic [7:0] d = 8'h55;
  logic [7:0] x = 0;
  logic [7:0] r = 0;

  function automatic void fw(logic [7:0] v);
    x = v;
  endfunction

  always @(posedge clk) begin
    fw(a);
    r = x;
  end

  initial begin
    #STEP;
    clk = 1;
    x <= d;  // Nonblocking update from another process in the same time step
    #STEP;
    if (x !== 8'h55 || r !== 8'h22) $fatal(1, "got x=%h r=%h, expected 55 22", x, r);
    $info("PASSED");
  end
endmodule
