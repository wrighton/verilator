// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic clk = 1'b0;
  int n = 0;
  always @(posedge clk) n <= n + 1;
  // $stop at the edge ends the simulation in the Active region: neither the rest of its process
  // nor what the nonblocking assignment of the edge wakes prints
  always @(posedge clk) begin
    if (n == 1) begin
      $display("[%0t] S before", $time);
      $stop;
      $display("[%0t] S after", $time);
    end
  end
  always @(n) $display("[%0t] N %0d", $time, n);
  // Logic for other threads
  int a = 1, b = 2, c = 3, d = 4;
  always @(posedge clk) a <= a + b;
  always @(posedge clk) b <= b ^ c;
  always @(posedge clk) c <= c + d;
  always @(posedge clk) d <= d * 3;
  initial forever begin
    #5 clk = 1'b1;
    #5 clk = 1'b0;
  end
endmodule
