// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill of the top ends the attempts of a hierarchical block executing then, not one
// starting after it (IEEE 1800-2023 20.11)

module sub (
    input logic clk,
    input int n,
    output int f,
    output int p
);  /*verilator hier_block*/
  // Fails on its next tick, unless a kill before it ends it
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++f;
  // Starts after the kill, so passes on its next tick
  assert property (@(posedge clk) n == 2 |=> 1'b1) ++p;
endmodule

module t;
  logic clk = 0;
  int n = 0;
  int f, p;
  sub u_sub (
      .clk(clk),
      .n(n),
      .f(f),
      .p(p)
  );

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 4; ++n) begin
      #5 clk = 1;
      #3;
      // Between the ticks of n == 1 and n == 2
      if (n == 1) begin
        $assertkill;
        $asserton;
      end
      #2 clk = 0;
    end
    if (f != 0) $stop;
    if (p != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
