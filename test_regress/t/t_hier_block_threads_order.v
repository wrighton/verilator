// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

`ifdef TEST_NAME_UNDERSCORES
 `define SUB sub__x
`else
 `define SUB sub
`endif
// verilog_format: on

// Reports from its processes to C++ code that finds two threads evaluating one instance
module `SUB (
    input logic clk,
    input int id,
    input logic [31:0] a,
    input logic [31:0] b,
    output logic [31:0] sum,
    output logic [31:0] mix
);
  /*verilator hier_block*/
  import "DPI-C" function void sub_eval(input int id);
  initial sum = 0;
  always @(posedge clk) begin
    sub_eval(id);
    sum <= sum + a;
  end
  always_comb begin
    sub_eval(id);
    mix = sum ^ b;
  end
endmodule

module t (
    input clk
);
  import "DPI-C" function int sub_collisions();
  import "DPI-C" function int sub_most_at_once();

`ifdef TEST_ONE_BLOCK
  localparam int SUBS = 1;
`else
  localparam int SUBS = 2;
`endif
  int cyc = 0;

  // No nonblocking assignment changes an input of an instance, and none is read at the edge it
  // changes at
  for (genvar i = 0; i < SUBS; ++i) begin : g
    logic [31:0] a = 0;
    logic [31:0] b = 0;
    logic [31:0] sum;
    logic [31:0] mix;
    logic [31:0] exp = 0;
    always @(negedge clk) a = a + i + 1;
    always @(posedge clk) b = b + i + 5;
    `SUB u_sub (
        .clk(clk),
        .id(i),
        .a(a),
        .b(b),
        .sum(sum),
        .mix(mix)
    );
    always @(posedge clk) exp <= exp + a;
    always @(negedge clk) begin
      `checkh(sum, exp);
      `checkh(mix, exp ^ b);
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 40) begin
      `checkh(sub_collisions(), 0);
`ifndef TEST_ONE_BLOCK
      // Different instances do run at the same time
      `checkh(sub_most_at_once() > 1, 1'b1);
`endif
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
