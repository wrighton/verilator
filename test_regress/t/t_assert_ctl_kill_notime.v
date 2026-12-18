// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill an action calls ends the attempts, also of its tick, on the next clock event
// (IEEE 1800-2023 20.11), also in a model whose time never advances

module t (
    input clk
);
  int n = 0;
  int fails = 0;
  always @(posedge clk) n <= n + 1;
  assert property (@(posedge clk) n != 1)
  else begin
    $assertkill;
    $asserton;
  end
  // The attempt of the kill's tick fails on the next, unless the kill ends it
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++fails;
  always @(posedge clk) begin
    if (n == 4) begin
      if (fails != 0) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
