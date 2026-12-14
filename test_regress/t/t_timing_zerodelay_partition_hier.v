// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module leaf_pure (
    input logic clk,
    input logic [31:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] acc = 0;
  always_ff @(posedge clk) acc <= acc + din;
  assign dout = acc ^ 32'h5a5a_0001;
endmodule

module sub_pure (
    input logic clk,
    input logic [31:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  leaf_pure u_leaf (
      .clk(clk),
      .din(din),
      .dout(dout)
  );
endmodule

module t;
  logic clk = 1'b0;
  logic [31:0] din = 32'd3;
  logic [31:0] dout_a;
  logic [31:0] dout_b;
  int pub_v  /*verilator public_flat_rw*/ = 0;

  sub_pure u_a (
      .clk(clk),
      .din(din),
      .dout(dout_a)
  );
  sub_pure u_b (
      .clk(clk),
      .din(din + 32'd1),
      .dout(dout_b)
  );

  // Code after #0 with a side effect and public variable access must not pin
  // pure (including nested) hierarchical blocks out of 'nba'.
  initial begin
    @(posedge clk);
    #0 begin
      pub_v = 1;
      $write("after #0 pub_v=%0d\n", pub_v);
    end
  end

  initial begin
    #1;
    clk = 1'b1;
    #1;
    clk = 1'b0;
    #1;
    clk = 1'b1;
    #1;
    `checkd(dout_a, 32'd6 ^ 32'h5a5a_0001);
    `checkd(dout_b, 32'd8 ^ 32'h5a5a_0001);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
