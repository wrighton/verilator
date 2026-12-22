// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish in combinational logic of an input, in the Active region of the change
module sub_comb (
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_comb begin
    q = d + 7'd1;
    if (d == 7'd9) $finish;
  end
endmodule

// A $finish in combinational logic of what a nonblocking assignment writes, after the Inactive
// region
module sub_post (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic [6:0] r = 7'd0;
  always_ff @(posedge clk) r <= d;
  always_comb if (r == 7'd12) $finish;
endmodule

// A $finish in combinational logic of an input and of what a nonblocking assignment writes
module sub_mix (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic [6:0] r = 7'd0;
  always_ff @(posedge clk) r <= d;
  always_comb if (d == 7'd100 && r == 7'd100) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] q;
  int marker = 0;

  sub_comb u_comb (
      .d(d),
      .q(q)
  );
  sub_mix u_mix (
      .clk(clk),
      .d(d)
  );
  sub_post u_post (
      .clk(clk),
      .d(d)
  );

  always @(posedge clk) d = d + 7'd3;

  // The $finish at the edge where d becomes 9 drops the code after this #0
  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 2);
    `checkd(q, 10);
    $write("*-* All Finished *-*\n");
  end
endmodule
