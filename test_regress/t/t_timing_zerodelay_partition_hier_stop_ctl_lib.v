// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assertions checked at a clock edge, before code after a #0 makes another library turn the
// assertion controls off: the checks at that edge still count, as in the flat model
module sub_ctl (
    input logic off
);
  /*verilator hier_block*/
  always @(posedge off) $assertoff;
endmodule

module sub_imm (
    input logic clk,
    output int cnt
);
  /*verilator hier_block*/
  int n = 0;
  assign cnt = n;
  always_ff @(posedge clk) assert (0) else n = n + 1;
endmodule

module sub_fin (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  assert property (@(posedge clk) d != 7'd6)
  else $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic off = 1'b0;
  int cnt;

  sub_ctl u_ctl (.off(off));
  sub_imm u_imm (
      .clk(clk),
      .cnt(cnt)
  );
  sub_fin u_fin (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // At the third edge, when d is 6
  always @(posedge clk) begin
    #0 off = (d == 7'd6);
  end

  initial begin
    repeat (8) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    $finish;
  end

  final begin
    `checkd(cnt, 3);
    `checkd($time, 5);
    $write("*-* All Finished *-*\n");
  end
endmodule
