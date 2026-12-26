// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks with a process writing one part of a variable at a varying index, then
// reading another part, which another process writes from a register: the outputs follow the
// register, as those of the same blocks instantiated directly, when the model using the blocks
// evaluates them again with the same inputs

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define PART_BODY \
  logic [7:0] c = 0; \
  always_ff @(posedge clk) c <= c + 8'd3; \
  if (SHAPE == 0) begin : g_tag \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    always_comb p.tag = c; \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ a; end \
  end else if (SHAPE == 1) begin : g_last \
    struct packed { logic [3:0][7:0] low; logic [7:0] last; } p; \
    always_comb p.last = c; \
    always_comb begin p.low[i] = a; y = p.last ^ a; end \
  end else if (SHAPE == 2) begin : g_uneven \
    struct packed { logic [3:0] tag; logic [2:0][2:0] data; } p; \
    always_comb p.tag = c[3:0]; \
    always_comb begin p.data[i] = 3'd1; y = {4'd0, p.tag} ^ a; end \
  end else if (SHAPE == 3) begin : g_uneven_reg \
    struct packed { logic [3:0] tag; logic [2:0][2:0] data; } p; \
    logic [1:0] k = 0; \
    always_ff @(negedge clk) if (&c) k <= 2; \
    always_comb p.tag = c[3:0]; \
    always_comb begin p.data[k] = 3'd1; y = {4'd0, p.tag & {4{p.data[k][0]}}} ^ a; end \
  end else if (SHAPE == 4) begin : g_star \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    always_comb p.tag = c; \
    always @* begin p.data[i] = 8'd1; y = p.tag ^ a; end \
  end else if (SHAPE == 5) begin : g_array \
    logic [7:0] m [4]; \
    wire [1:0] w = i | 2'd1; \
    assign m[0] = c; \
    always_comb begin m[w] = a; y = m[0] ^ a; end \
  end else if (SHAPE == 6) begin : g_bits \
    logic [63:0] v = 0; \
    assign v[63:56] = c; \
    always_comb begin v[{1'b0, a[5:1]} +: 4] = a[3:0]; y = v[63:56] ^ a; end \
  end else if (SHAPE == 7) begin : g_bits_low \
    logic [63:0] v; \
    assign v[63:56] = c; \
    always_comb begin v[{4'd0, i} +: 4] = a[3:0]; y = v[63:56] ^ a; end \
  end else if (SHAPE == 8) begin : g_latch \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    always_comb p.tag = c; \
    always_latch begin if (i != 0) p.data[i] = a; y = p.tag ^ a; end \
  end else if (SHAPE == 9) begin : g_many \
    struct packed { logic [3:0][7:0] lo; logic [3:0][7:0] hi; } p; \
    for (genvar g = 0; g < 4; ++g) always_comb p.hi[g] = c + 8'(g); \
    always_comb begin p.lo[i] = a; y = p.hi[i] ^ p.lo[i]; end \
  end else if (SHAPE == 10) begin : g_two \
    struct packed { \
      logic [7:0] tag; logic [7:0] ex; logic [3:0][7:0] lo; logic [3:0][7:0] hi; \
    } p; \
    logic [15:0] t; \
    always_comb p.tag = c + 8'd1; \
    always_comb begin p.lo[i] = a; p.ex = c; t = {p.ex, p.tag}; end \
    always_comb begin p.hi[i] = 8'd2; y = p.ex ^ a ^ t[15:8] ^ t[7:0]; end \
  end else if (SHAPE == 11) begin : g_unpacked \
    struct { logic [7:0] tag; logic [7:0] data [4]; } p; \
    always @(posedge clk) p.tag <= c; \
    always_comb begin p.data[i] = a; y = p.tag ^ a; end \
  end else if (SHAPE == 12) begin : g_func \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    function automatic logic [7:0] f(input logic [7:0] v, input int depth); \
      return depth > 0 ? f(v, depth - 1) : v ^ a; \
    endfunction \
    always_comb p.tag = c; \
    always_comb begin p.data[i] = 8'hff; y = f(p.tag, 1); end \
  end else if (SHAPE == 13) begin : g_func_reads \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    function automatic logic [7:0] f(input int depth); \
      return depth > 0 ? f(depth - 1) : p.tag; \
    endfunction \
    always_comb p.tag = c; \
    always_comb begin p.data[i] = 8'hff; y = f(1) ^ a; end \
  end else begin : g_print \
    struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
    always_comb p.tag = c; \
    always_comb begin p.data[i] = 8'hff; if (a == 8'h7f) $write("never\n"); y = p.tag ^ a; end \
  end
// verilog_format: on

module part_h #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `PART_BODY
endmodule

module part_r #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  `PART_BODY
endmodule

// The real output keeps the model using the block from reusing its results
module real_h #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y,
    output real r
);
  /*verilator hier_block*/
  assign r = 0.0;
  `PART_BODY
endmodule

// The results of this block may be reused: reading back 'store' at 'sel_i' only reaches the four
// low elements, which the same process has written before in the same run, not the others, which
// follow a register
module own_h (
    input clk,
    input [1:0] sel_i,
    input [7:0] a,
    output logic [11:0] sum
);
  /*verilator hier_block*/
  logic [7:0] n_clk = 0;
  always_ff @(posedge clk) n_clk <= n_clk + 8'd3;
  logic [7:0][4:0] store;
  logic [4:0] rd;
  assign store[4] = n_clk[4:0];
  always_comb store[7:5] = 15'(n_clk) * 15'd97;
  always_comb begin
    store[3:0] = 20'(a) * 20'd3001;
    // At a varying index too, so that the reads below are kept
    store[sel_i] = a[6:2];
    rd = store[~sel_i] + store[sel_i];
  end
  always_comb sum = 12'(store[7:5] % 15'd500) + 12'(store[4]) + {1'b0, rd, 6'd0};
endmodule

module t;
  localparam int SHAPES = 15;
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
    part_h #(.SHAPE(g)) uh (
        .clk,
        .i,
        .a,
        .y(yh[g])
    );
    part_r #(.SHAPE(g)) ur (
        .clk,
        .i,
        .a,
        .y(yr[g])
    );
  end
  wire [7:0] y0, y12;
  real r0, r12;
  real_h #(.SHAPE(0)) u0 (
      .clk,
      .i,
      .a,
      .y(y0),
      .r(r0)
  );
  real_h #(.SHAPE(12)) u12 (
      .clk,
      .i,
      .a,
      .y(y12),
      .r(r12)
  );
  wire [11:0] own_out;
  own_h own (
      .clk,
      .sel_i(i),
      .a,
      .sum(own_out)
  );
  // The output of 'own' calculated with numbers instead of elements
  function automatic int own_exp(int n_clk, int value, int sel_i);
    int other_i;
    other_i = value * 3001;
    for (int k = sel_i; k < 3; ++k) other_i /= 32;
    return n_clk * 97 % 500 + n_clk % 32 + (other_i + value / 4) % 32 * 64;
  endfunction

  always #5 clk = ~clk;
  always @(posedge clk) count <= count + 8'd3;

  initial begin
    for (int n = 0; n < 40; ++n) begin
      @(posedge clk);
      #1;
      n1 = !n1;
      n2 = !n2;
      #1;
      `checkh(yh[0], count ^ a);
      `checkh(yh[12], count ^ a);
      `checkh(yh[13], count ^ a);
      `checkh(y0, count ^ a);
      `checkh(y12, count ^ a);
      `checkh(int'(own_out), own_exp(int'(count), int'(a), int'(i)));
      for (int s = 0; s < SHAPES; ++s) `checkh(yh[s], yr[s]);
      if (n % 8 == 5) ra = ra + 8'h11;
      if (n % 8 == 7) i = i + 2'd1;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
