// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The results of a hierarchical block may be reused for the same inputs, also if its logic has
// deferred reports, of a 'unique if', and selects at positions calculated once, before the selects

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reads a rotating vector at a calculated position
module sub (
    input clk,
    input [15:0] in,
    output logic [7:0] out,
    output logic [2:0] code
);
  logic [63:0] rot = 64'h9e37_79b9_7f4a_7c15;
  always_ff @(posedge clk) rot <= {rot[0], rot[63:1]};

  wire [5:0] pos = 6'(in[5:0] * 6'd11 + in[11:6]) ^ {in[15:12], 2'b01};
  assign out = {rot[pos+:3], rot[pos-:2], rot[pos^6'd32], 2'(in[1:0])};

  always_comb begin
    code = 3'd7;
    unique if (in[15:13] == 3'd0) code = 3'd1;
    else if (in[15:13] == 3'd1 || in[15:13] == 3'd6) code = 3'd2;
    else if (in[15:14] == 2'd1) code = {1'b1, in[13:12]};
    else if (in[15:13] == 3'd4 || in[15:13] == 3'd5 || in[15:13] == 3'd7) code = 3'd0;
  end
endmodule

module sub_hier (
    input clk,
    input [15:0] in,
    output [7:0] out,
    output [2:0] code
);
  /*verilator hier_block*/
  sub u (.*);
endmodule

module t;
  logic clk = 0;
  logic [15:0] in = 16'h1234;
  wire [7:0] hier_out, out;
  wire [2:0] hier_code, code;
  logic [7:0] prev_out;
  int n_clk = 0;  // Changes of the result by the clock only
  int n_in = 0;  // By the inputs only

  sub_hier u_hier (
      .out(hier_out),
      .code(hier_code),
      .*
  );
  sub u_ref (.*);

  task automatic check();
    #1;
    `checkh(hier_out, out);
    `checkh(hier_code, code);
  endtask

  initial begin
    for (int n = 0; n < 40; ++n) begin
      check();
      prev_out = out;
      // The clock without new inputs, or new inputs without the clock, or both
      if (n % 3 != 0) clk = !clk;
      if (n % 3 != 1) in = in * 16'd40503 + 16'd12345;
      check();
      if (out != prev_out && n % 3 == 1) ++n_clk;
      if (out != prev_out && n % 3 == 0) ++n_in;
      // Neither
      check();
    end
    if (n_clk == 0 || n_in == 0) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
