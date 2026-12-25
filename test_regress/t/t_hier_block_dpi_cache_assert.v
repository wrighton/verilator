// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block with a concurrent assertion of a range delay, disabled by a data input,
// reports its failures as the same block instantiated directly, also while the model using it
// turns assertions off and on; so does one whose output an immediate assertion decides by a jump

module hblk (
    input clk,
    input mute,
    input [3:0] a,
    output logic [6:0] o
);
  /*verilator hier_block*/
  logic v = 0;
  logic [3:0] n = 0;
  always_ff @(posedge clk) begin
    v <= a[0];
    n <= n + a;
    o <= {n, v, a[1:0]};
  end
  assert property (@(posedge clk) disable iff (mute) n[2] ^ a[3] |=> ##[0:2] !v ##1 !n[1])
  else $error("Failed at %0t", $time);
endmodule

module jblk (
    input [3:0] a,
    input [3:0] s,
    output logic [3:0] o
);
  /*verilator hier_block*/
  always_comb begin : lp
    o = a;
    assert (a[1])
    else disable lp;
    o = s;
  end
endmodule

module t;
  logic clk = 0;
  logic mute = 1;
  logic [3:0] a = 0;
  wire [6:0] o;
  hblk u (
      .clk,
      .mute,
      .a,
      .o
  );
  wire [3:0] jo;
  jblk uj (
      .a,
      .s(a ^ 4'h5),
      .o(jo)
  );
  initial begin
    #3 mute = 0;
    for (int k = 0; k < 200; k++) begin
      #5 clk = 1;
      #2 a <= a + 4'd3 + 4'(k[4:2]);
      if (k % 41 == 17) mute = 1;
      if (k % 41 == 22) mute = 0;
      if (k == 120) $assertoff;
      if (k == 150) $asserton;
      #1 $display("O %0t %0d %0d", $time, o, jo);
      #2 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
