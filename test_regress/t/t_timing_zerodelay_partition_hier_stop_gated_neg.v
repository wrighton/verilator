// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish clocked by a clock an input gates
module sub_gate (
    input logic clk,
    input logic en,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic gclk;
  assign gclk = clk & en;
  always_ff @(posedge gclk) if (d == 7'd100) $finish;
endmodule

// A $finish clocked by a clock gated on the time
module sub_time (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic gclk;
  assign gclk = clk & ($time > 4);
  always_ff @(posedge gclk) if (d == 7'd100) $finish;
endmodule

// A $finish clocked by a clock gated on a class member a nonblocking assignment writes
module sub_member (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  class Gate;
    bit en = 1'b0;
  endclass
  Gate g = new;
  logic gclk;
  always_ff @(negedge clk) g.en <= (d >= 7'd6);
  assign gclk = clk & g.en;
  always_ff @(posedge gclk) if (d == 7'd100) $finish;
endmodule

// A $finish clocked by a clock gated on an enable a nonblocking assignment writes
module sub_nba (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic en_q = 1'b0;
  logic gclk;
  always_ff @(negedge clk) en_q <= (d >= 7'd6);
  assign gclk = clk & en_q;
  always_ff @(posedge gclk) if (d == 7'd100) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic en = 1'b1;
  logic [6:0] d = 7'd0;
  int marker = 0;

  sub_gate u_gate (
      .clk(clk),
      .en(en),
      .d(d)
  );
  sub_time u_time (
      .clk(clk),
      .d(d)
  );
  sub_member u_member (
      .clk(clk),
      .d(d)
  );
  sub_nba u_nba (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial begin
    repeat (8) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    if (marker != 8) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
