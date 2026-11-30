// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clock gate per storage entry, so most triggers are idle in each cycle
module cgc (
    input logic clk,
    input logic en,
    output logic gclk
);
  logic en_l;
  always_latch if (!clk) en_l = en;
  assign gclk = clk & en_l;
endmodule

module fifo (
    input logic clk,
    input logic push,
    input logic [15:0] din,
    output logic [15:0] mem[0:7]
);
  logic [2:0] wptr = '0;
  always_ff @(posedge clk) if (push) wptr <= wptr + 1'b1;
  for (genvar e = 0; e < 8; ++e) begin : g
    logic gclk;
    cgc u_cgc (.clk(clk), .en(push && wptr == 3'(e)), .gclk(gclk));
    always_ff @(posedge gclk) mem[e] <= din ^ 16'(e);
  end
endmodule

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  // A second clock in another phase, so the triggers of the two halves fire apart
  logic clk2 = 1'b0;
  initial begin
    #2;
    forever #5 clk2 = ~clk2;
  end
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  // Each FIFO pushes in its own cycles, many cycles push nothing
  logic [15:0] mems [0:31][0:7];
  logic [15:0] refs [0:31][0:7];
  logic valid [0:31][0:7];
  logic [15:0] din = 16'h1;
  always_ff @(posedge clk) din <= din * 16'd5 + 16'd3;
  for (genvar f = 0; f < 32; ++f) begin : gf
    wire push = ((cyc + f * 3) % 11 == 0) || (cyc > 100 && cyc < 110 && f < 4);
    wire fclk = (f % 2 == 0) ? clk : clk2;
    fifo u (.clk(fclk), .push(push), .din(din + 16'(f)), .mem(mems[f]));
    // Reference without clock gating
    logic [2:0] wptr = '0;
    initial for (int e = 0; e < 8; ++e) valid[f][e] = 1'b0;
    always @(posedge fclk) begin
      if (push) begin
        refs[f][wptr] <= (din + 16'(f)) ^ 16'(wptr);
        valid[f][wptr] <= 1'b1;
        wptr <= wptr + 1'b1;
      end
    end
  end

  always @(negedge clk) begin
    for (int f = 0; f < 32; ++f) begin
      for (int e = 0; e < 8; ++e) begin
        if (valid[f][e]) `checkh(mems[f][e], refs[f][e]);
      end
    end
    if (cyc == 1200) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
