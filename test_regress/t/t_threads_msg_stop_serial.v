// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic clk = 1'b0;
  initial begin
    repeat (7) begin
      #5 clk = 1'b1;
      #5 clk = 1'b0;
    end
    $finish;
  end
  int f0 = 0;
  int f1 = 0;
  int f2 = 0;
  int f3 = 0;
  always @(posedge clk) f0 <= f0 + 1;
  always @(posedge clk) f1 <= f1 + 1;
  always @(posedge clk) f2 <= f2 + f0;
  always @(posedge clk) f3 <= f3 + f1;
  // The prints at the edge come before what the nonblocking assignments wake, and before the
  // $stop there, also when the evaluation is too small to run in parallel
  int e = 0;
  always @(posedge clk) begin
    e <= e + 1;
    $display("[%0t] E %0d", $time, e);
  end
  int n = 0;
  always @(posedge clk) n <= n + 1;
  always @(n) $display("[%0t] N %0d", $time, n);
  int s = 0;
  always @(posedge clk) s <= s + 1;
  always @(s)
    if (s == 2) begin
      $display("[%0t] S", $time);
      $stop;
    end
endmodule
