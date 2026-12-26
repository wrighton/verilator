// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks with a process reading what another process writes without running it: as
// the reader may write it, too, only under a condition, or as the writer waits. The outputs
// follow the written value, as those of the same blocks instantiated directly, when the model
// using the blocks evaluates them again with the same inputs

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define SEEN_BODY \
  localparam logic [7:0] NEVER = 8'h7f;  /* No value of 'a' */ \
  logic [7:0] w = 0; \
  logic [7:0] q [4]; \
  struct packed { logic [7:0] tag; logic [3:0][7:0] data; } p; \
  initial p.tag = 0; \
  initial q[0] = 0; \
  if (SHAPE == 0) begin : g_if \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin if (a == NEVER) w = a; y = w ^ a; end \
  end else if (SHAPE == 1) begin : g_case \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin case (a) NEVER: w = a; default: ; endcase y = w ^ a; end \
  end else if (SHAPE == 2) begin : g_loop \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin for (int k = 0; k < (a == NEVER ? 2 : 0); ++k) w = a; y = w ^ a; end \
  end else if (SHAPE == 3) begin : g_task \
    task automatic set; if (a == NEVER) w = a; endtask \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin if (i[0] | 1'b1) set; y = w ^ a; end \
  end else if (SHAPE == 4) begin : g_element \
    always @(posedge clk) q[0] = q[0] + 8'd3; \
    always @* begin if (a == NEVER) q[0] = a; y = q[0] ^ a; end \
  end else if (SHAPE == 5) begin : g_chain \
    logic [7:0] next; \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin if (a == NEVER) w = a; next = w + 8'd1; end \
    always_comb y = (next - 8'd1) ^ a; \
  end else if (SHAPE == 6) begin : g_initial_waits \
    initial forever begin @(posedge clk); p.tag = p.tag + 8'd3; end \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ a; end \
  end else if (SHAPE == 7) begin : g_always_waits \
    always begin @(posedge clk); p.tag = p.tag + 8'd3; @(negedge clk); end \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ a; end \
  end else if (SHAPE == 8) begin : g_waits_twice \
    logic [7:0] z = 0;  /* Runs the reader, but at another time */ \
    always begin @(posedge clk); p.tag = p.tag + 8'd3; @(negedge clk); z = z + 8'd0; end \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ z ^ a; end \
  end else if (SHAPE == 9) begin : g_disabled \
    always @(posedge clk) w = w + 8'd3; \
    always @* begin : ends if (a == NEVER) w = a; y = w ^ a; end \
    always @(negedge clk) if (a == NEVER) disable ends; \
  end else if (SHAPE == 10) begin : g_cast \
    typedef enum logic [7:0] { ONLY = NEVER } only_t; \
    only_t e = only_t'(0); \
    int fits; \
    always @(posedge clk) e = only_t'(e + 8'd3); \
    always @* begin fits = $cast(e, a); y = e ^ a; end \
  end else if (SHAPE == 11) begin : g_disable_fork \
    always begin @(posedge clk); disable fork; p.tag = p.tag + 8'd3; @(negedge clk); end \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ a; end \
  end else begin : g_writer_task \
    task automatic set(input int depth); \
      if (depth > 0) set(depth - 1); else p.tag = p.tag + 8'd3; \
    endtask \
    initial forever begin @(posedge clk); set(1); end \
    always_comb begin p.data[i] = 8'hff; y = p.tag ^ a; end \
  end
// verilog_format: on

module seen_h #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `SEEN_BODY
endmodule

module seen_r #(
    parameter int SHAPE = 0
) (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  `SEEN_BODY
endmodule

// Each process reads 'tmp' only after surely writing it, so the results are reused
module sure_h (
    input clk,
    input [7:0] a,
    output logic [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd3;
  logic [7:0] tmp;
  logic [7:0] part;
  always @* begin
    tmp = c + 8'd1;
    if (a[0]) tmp = tmp + 8'd1;
    part = tmp - {7'd0, a[0]};
  end
  always @* begin
    tmp = part ^ a;
    y = tmp;
  end
endmodule

// The writer is another block within the block
module inner_h (
    input clk,
    output logic [7:0] q
);
  /*verilator hier_block*/
  initial q = 0;
  always_ff @(posedge clk) q <= q + 8'd3;
endmodule

module outer_h (
    input clk,
    input [1:0] i,
    input [7:0] a,
    output logic [7:0] y
);
  /*verilator hier_block*/
  struct packed {
    logic [7:0] tag;
    logic [3:0][7:0] data;
  } p;
  function automatic logic [7:0] same(input logic [7:0] value, input int depth);
    return depth > 0 ? same(value, depth - 1) : value;
  endfunction
  inner_h u_inner (
      .clk,
      .q(p.tag)
  );
  always_comb begin
    p.data[i] = 8'hff;
    y = p.tag ^ same(a, 1);
  end
endmodule

module t;
  localparam int SHAPES = 13;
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
    seen_h #(.SHAPE(g)) uh (
        .clk,
        .i,
        .a,
        .y(yh[g])
    );
    seen_r #(.SHAPE(g)) ur (
        .clk,
        .i,
        .a,
        .y(yr[g])
    );
  end
  wire [7:0] youter;
  outer_h uouter (
      .clk,
      .i,
      .a,
      .y(youter)
  );
  wire [7:0] ysure;
  sure_h usure (
      .clk,
      .a,
      .y(ysure)
  );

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
      `checkh(youter, count ^ a);
      `checkh(ysure, (count + 8'd1) ^ a);
      if (n % 8 == 5) ra = ra + 8'h11;
      if (n % 8 == 7) i = i + 2'd1;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
