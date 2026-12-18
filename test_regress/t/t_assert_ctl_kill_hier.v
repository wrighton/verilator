// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill an action of a concurrent assertion of the top calls ends the attempts of a
// hierarchical block executing then, also of its tick (IEEE 1800-2023 20.11)

module sub (
    input logic clk,
    input int n,
    output int f
);  /*verilator hier_block*/
  // Fails on its next tick, unless the kill on its tick ends it
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++f;
endmodule

module t;
  logic clk = 0;
  int n = 0;
  int f;
  sub u_sub (
      .clk(clk),
      .n(n),
      .f(f)
  );
  assert property (@(posedge clk) n != 1)
  else begin
    $assertkill;
    $asserton;
  end

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 4; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    if (f != 0) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
