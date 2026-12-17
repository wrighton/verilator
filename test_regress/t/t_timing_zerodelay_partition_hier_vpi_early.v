// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_comb (
    input logic [6:0] d,
    output logic [6:0] y
);
  /*verilator hier_block*/
  logic [6:0] pub  /*verilator public_flat_rd*/;
  assign pub = d + 7'd3;
  assign y = pub;
endmodule

module t;
  import "DPI-C" function int peek(input string name);

  logic clk = 1'b0;

  // C code before #0 reads through the VPI a public variable of a library that code
  // after the #0 updates, so it runs before that update
  logic [6:0] db = 7'd0;
  logic [6:0] yb;
  int seen = 0;
  sub_comb u_b (
      .d(db),
      .y(yb)
  );
  always @(posedge clk) begin
    #0 db = db + 7'd2;
  end
  always @(posedge clk) seen = peek("t.u_b.pub");

  initial begin
    for (int i = 1; i <= 20; ++i) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      `checkd(yb, 7'(2 * i + 3));
      `checkd(seen, 2 * (i - 1) + 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
