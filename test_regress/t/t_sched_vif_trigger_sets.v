// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface Iface (
    input clk
);
  logic [15:0] n = 0;
  logic [15:0] m = 0;
  always_ff @(posedge clk) n <= n + 1;
endinterface

// Each block reads another virtual interface of the same type, so may run on a change in any of the
// instances of that
module t;
  logic clk = 0;
  Iface i0 (clk);
  virtual Iface v0;
  logic [15:0] y0;
  always_comb y0 = v0.n + v0.m + 16'd0;
  always @(negedge clk) v0.m <= v0.m + 2;
  Iface i1 (clk);
  virtual Iface v1;
  logic [15:0] y1;
  always_comb y1 = v1.n + v1.m + 16'd1;
  always @(negedge clk) v1.m <= v1.m + 2;
  Iface i2 (clk);
  virtual Iface v2;
  logic [15:0] y2;
  always_comb y2 = v2.n + v2.m + 16'd2;
  always @(negedge clk) v2.m <= v2.m + 2;
  Iface i3 (clk);
  virtual Iface v3;
  logic [15:0] y3;
  always_comb y3 = v3.n + v3.m + 16'd3;
  always @(negedge clk) v3.m <= v3.m + 2;
  Iface i4 (clk);
  virtual Iface v4;
  logic [15:0] y4;
  always_comb y4 = v4.n + v4.m + 16'd4;
  always @(negedge clk) v4.m <= v4.m + 2;
  Iface i5 (clk);
  virtual Iface v5;
  logic [15:0] y5;
  always_comb y5 = v5.n + v5.m + 16'd5;
  always @(negedge clk) v5.m <= v5.m + 2;
  Iface i6 (clk);
  virtual Iface v6;
  logic [15:0] y6;
  always_comb y6 = v6.n + v6.m + 16'd6;
  always @(negedge clk) v6.m <= v6.m + 2;
  Iface i7 (clk);
  virtual Iface v7;
  logic [15:0] y7;
  always_comb y7 = v7.n + v7.m + 16'd7;
  always @(negedge clk) v7.m <= v7.m + 2;

  initial begin
    v0 = i0;
    v1 = i1;
    v2 = i2;
    v3 = i3;
    v4 = i4;
    v5 = i5;
    v6 = i6;
    v7 = i7;
    for (int i = 1; i < 4; ++i) begin
      #5 clk = 1;
      #1;
      `checkd(y0, 16'(3 * i - 2));
      `checkd(y1, 16'(3 * i - 1));
      `checkd(y2, 16'(3 * i));
      `checkd(y3, 16'(3 * i + 1));
      `checkd(y4, 16'(3 * i + 2));
      `checkd(y5, 16'(3 * i + 3));
      `checkd(y6, 16'(3 * i + 4));
      `checkd(y7, 16'(3 * i + 5));
      #4 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
