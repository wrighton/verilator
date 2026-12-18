// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill of the C++ API between clock events ends every attempt executing then, not one
// starting after it (IEEE 1800-2023 20.11), also in a design calling one

module t (
    input clk
);
  int n = 0;
  int fails = 0;
  always @(posedge clk) n <= n + 1;
  // A kill of the design, never called
  initial if (n == 99) $assertkill;
  // Started on the tick of n == 2, before the kill, so ended by it
  assert property (@(posedge clk) n == 2 |-> ##1 1'b0)
  else ++fails;
  assert property (@(posedge clk) n == 2 |-> ##2 1'b0)
  else ++fails;
  assert property (@(posedge clk) n == 2 |-> ##3 1'b0)
  else ++fails;
  assert property (@(posedge clk) n == 2 |-> ##4 1'b0)
  else ++fails;
  // Started after the kill, so fails
  int late_fails = 0;
  assert property (@(posedge clk) n == 3 |-> ##1 1'b0)
  else ++late_fails;
  always @(posedge clk) begin
    if (n == 8) begin
      $display("fails=%0d late_fails=%0d", fails, late_fails);
      if (fails != 0) $stop;
      if (late_fails != 1) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
