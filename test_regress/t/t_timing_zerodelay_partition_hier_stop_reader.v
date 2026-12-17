// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish in the Active region, at the edge that also updates an output
module sub_fin (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_ff @(posedge clk) begin
    q <= d;
    if (d == 7'd9) $finish;
  end
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] q;
  int marker = 0;
  int seen = -1;
  // A variable public to VPI that the code after the #0 reads
  int step /*verilator public_flat_rd*/ = 1;

  sub_fin u_fin (
      .clk(clk),
      .d(d),
      .q(q)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The $finish at the edge where d is 9 drops the code after this #0
  always @(posedge clk) begin
    #0 marker = marker + step;
  end

  // Logic the output updates in the same time step, after the $finish, reads what it writes
  always @(q) if (q == 7'd9) seen = marker;

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(seen, 3);
    $write("*-* All Finished *-*\n");
  end
endmodule
