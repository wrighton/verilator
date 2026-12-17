// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_pub (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  logic [6:0] r  /*verilator public_flat_rw*/ = 7'd0;
  always_ff @(posedge clk) r <= d + 7'd1;
  assign q = r;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] q;
  logic [6:0] mark  /*verilator public_flat_rw*/ = 7'd0;

  sub_pub u_pub (
      .clk(clk),
      .d(d),
      .q(q)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // Code after #0 with a side effect, accessing a variable public to VPI, but running no C
  // code, cannot access the variables of the library, so it does not keep it in 'act'
  always @(posedge clk) begin
    #0 mark = mark + 7'd1;
    $write("after #0 %0d\n", mark);
  end

  initial begin
    for (int i = 1; i <= 20; ++i) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      `checkd(mark, 7'(i));
      `checkd(d, 7'(3 * i));
      `checkd(q, 7'(3 * (i - 1) + 1));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
