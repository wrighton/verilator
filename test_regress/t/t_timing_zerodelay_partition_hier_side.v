// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_side (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  /*verilator hier_block*/
  logic [7:0] q = 8'd0;
  always_ff @(posedge clk) begin
    q <= din;
    $write("sub_side=%0d\n", din);
  end
  assign dout = q;
endmodule

module sub_pure (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  /*verilator hier_block*/
  logic [7:0] q = 8'd0;
  logic [7:0] base;
  function automatic logic [7:0] inc(input logic [7:0] v);
    /*verilator no_inline_task*/
    return v + 8'd1;
  endfunction
  initial base = 8'd2;
  always_ff @(posedge clk) q <= inc(din);
  assign dout = q + base;
endmodule

module t;
  logic clk = 1'b0;
  logic [7:0] dout_s;
  logic [7:0] dout_p;

  sub_side u_side (
      .clk(clk),
      .din(8'd7),
      .dout(dout_s)
  );
  sub_pure u_pure (
      .clk(clk),
      .din(8'd7),
      .dout(dout_p)
  );

  // Code after #0 with a side effect keeps the library whose eval has a side
  // effect in 'act', but not the pure one
  initial begin
    @(posedge clk);
    #0 $write("after #0\n");
  end

  initial begin
    #1;
    clk = 1'b1;
    #1;
    `checkd(dout_s, 8'd7);
    `checkd(dout_p, 8'd10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
