// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  int cyc = 0;
  logic [7:0] a_i;
  tbi_pkg::word_t a_o;
  int ns_per_us;
  bit feature;
  logic [7:0] b_o;

  assign a_i = 8'(cyc) + 8'h05;

  tbi_blk_a #(
      .P(3)
  ) u_a (
      .i(a_i),
      .o(a_o),
      .ns_per_us(ns_per_us),
      .feature(feature)
  );
  int ns_x1000;
  tbi_blk_b u_b (
      .i(4'(cyc)),
      .o(b_o),
      .ns_x1000(ns_x1000)
  );
  logic [7:0] out_o;
  tbi_out u_out (
      .i(4'(cyc)),
      .o(out_o)
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc > 0) begin
      `checkh(a_o, a_i * 8'd2 + 8'h10 + 8'h03 + 8'h07 + 8'h05);
      `checkd(ns_per_us, 1000);
      `checkd(feature, 1'b1);
      `checkh(b_o, 8'(4'(cyc)) + 8'h21 + 8'h07 + 8'h02);
      `checkh(out_o, 8'(4'(cyc)) + 8'h30);
      `checkd(ns_x1000, 1500);
    end
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
