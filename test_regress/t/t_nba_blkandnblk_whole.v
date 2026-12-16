// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written whole by a blocking assignment in an always procedure, and in part at a
// run-time index by a nonblocking assignment, or the other way round, in IEEE 1800-2023 order
// (4.9.3, 4.9.4)
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [6:0] i = 0;
  int j = 0;
  logic c = 0;
  logic [6:0] x;  // Written whole by the blocking assignment
  int k2 = 0;
  logic b = 0;
  logic [6:0] v = 0;
  logic [6:0] y = 0;  // Written whole by the nonblocking assignment
  int checks = 0;

  always @(i) x = i;
  always @(posedge clk) x[j] <= c;
  always @(k2 or b) y[k2] = b;
  always @(posedge clk) y <= v;

  initial begin
    for (int k = 0; k < 7; ++k) begin
      logic [6:0] e;
      j = k;
      c = ~k[0];
      v = 7'(k * 9 + 1);
      #STEP;
      i = 7'(k * 3 + 2);
      k2 = k;
      b = 1;
      #STEP;
      if (x !== 7'(k * 3 + 2)) $fatal(1, "blocking: got %h", x);
      if (y[k] !== 1'b1) $fatal(1, "blocking part: got %h", y);
      clk = 1;  // Nonblocking updates, after the blocking writes in the same time step
      i = 7'(k * 5 + 64);
      b = 0;
      #STEP;
      e = 7'(k * 5 + 64);
      e[k] = ~k[0];
      if (x !== e) $fatal(1, "nonblocking part after blocking: got %h, expected %h", x, e);
      if (y !== 7'(k * 9 + 1)) $fatal(1, "nonblocking after blocking part: got %h", y);
      clk = 0;
      checks += 4;
    end
    if (checks != 28) $fatal(1, "checks=%0d", checks);
    $info("PASSED");
  end
endmodule
