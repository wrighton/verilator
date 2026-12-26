// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks with a variable a method writes, which a combinational process only reads.
// The outputs follow the written value, when the model using the blocks evaluates them again with
// the same inputs

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define METHOD_BODY \
  logic [7:0] q = 0; \
  class Static; static function void add(); q = q + 8'd3; endfunction endclass \
  class Object; function void add(); q = q + 8'd3; endfunction endclass \
  class Create; function new(); q = q + 8'd3; endfunction endclass \
  class Assign; static function void set(input logic [7:0] v); q = v; endfunction endclass \
  Object h = new; \
  Create made; \
  if (SHAPE == 0) begin : g_static \
    always @(posedge clk) Static::add(); \
    always @* if (a == 8'h7f) y = 0; else y = q ^ a; \
  end else if (SHAPE == 1) begin : g_object \
    always @(posedge clk) h.add(); \
    always @* if (a == 8'h7f) y = 0; else y = q ^ a; \
  end else if (SHAPE == 2) begin : g_new \
    always @(posedge clk) made = new; \
    always @* if (a == 8'h7f) y = 0; else y = q ^ a; \
  end else if (SHAPE == 3) begin : g_comb \
    logic [7:0] c = 0; \
    always_ff @(posedge clk) c <= c + 8'd3; \
    always_comb Assign::set(c); \
    always @* if (a == 8'h7f) y = 0; else y = q ^ a; \
  end else begin : g_chain \
    logic [7:0] r; \
    always @(posedge clk) h.add(); \
    always @* if (i == 2'd3) r = q; else r = q; \
    always_comb y = r ^ a; \
  end
// verilog_format: on

module method_h #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `METHOD_BODY
endmodule

module method_r #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  `METHOD_BODY
endmodule

module t;
  localparam int SHAPES = 5;
  logic clk = 0;
  logic n1 = 0;
  logic n2 = 0;
  logic [7:0] ra = 8'h5a;
  logic [1:0] i = 2'd1;
  logic [7:0] count = 0;
  // Computed again when n1 and n2 change, with the same value
  wire [7:0] a = ra ^ {8{n1 ^ n2}};
  wire [7:0] yh[SHAPES];
  wire [7:0] yr[SHAPES];
  for (genvar g = 0; g < SHAPES; ++g) begin : g_shape
    method_h #(.SHAPE(g)) uh (
        .clk,
        .i,
        .a,
        .y(yh[g])
    );
    method_r #(.SHAPE(g)) ur (
        .clk,
        .i,
        .a,
        .y(yr[g])
    );
  end

  always #5 clk = ~clk;
  always @(posedge clk) count <= count + 8'd3;

  initial begin
    for (int n = 0; n < 40; ++n) begin
      @(posedge clk);
      #1;
      n1 = !n1;
      n2 = !n2;
      #1;
      for (int s = 0; s < SHAPES; ++s) begin
        `checkh(yr[s], count ^ a);
        `checkh(yh[s], count ^ a);
      end
      if (n % 8 == 5) ra = ra + 8'h11;
      if (n % 8 == 7) i = i + 2'd1;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
