// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A block with two clocks of rising edges alone, both rising in one time step, and output in the
// block and after a #0 in the parent, so its update runs in 'act'. Each flop on one clock sees
// the value the flop on the other clock had before the edge.
module blk (
    input ca,
    input cb,
    output logic [6:0] qa = 7'h0,
    output logic [6:0] qb = 7'h0
);  /*verilator hier_block*/
  always_ff @(posedge ca) qa <= qa + 7'h1;
  always_ff @(posedge cb) qb <= qa;
  always_ff @(posedge ca) if (qa == 7'h7e) $display("wrapped");
endmodule

// The same, with a port named like the wrapper's update at falling edges
module blkc (
    input ca,
    input blkc_protectlib_clock_low,
    output logic [6:0] qa = 7'h0,
    output logic [6:0] qb = 7'h0
);  /*verilator hier_block*/
  always_ff @(posedge ca) qa <= qa + 7'h1;
  always_ff @(posedge blkc_protectlib_clock_low) qb <= qa;
  always_ff @(posedge ca) if (qa == 7'h7e) $display("wrapped");
endmodule

// A block of a single clock
module blko (
    input ca,
    input [6:0] d,
    output logic [6:0] qa = 7'h0
);  /*verilator hier_block*/
  always_ff @(posedge ca) qa <= qa + d;
  always_ff @(posedge ca) if (qa == 7'h7e) $display("wrapped");
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  // A second clock set at the edges of the first, in the same time step
  logic late = 0;
  always @(posedge clk) late = 1;
  always @(negedge clk) late = 0;

  wire [6:0] qa_x, qb_x, qa_y, qb_y;
  blk u_x (.ca(clk), .cb(late), .qa(qa_x), .qb(qb_x));
  blk u_y (.ca(late), .cb(clk), .qa(qa_y), .qb(qb_y));
  wire [6:0] qa_o;
  blko u_o (.ca(late), .d(7'h1), .qa(qa_o));
  wire [6:0] qa_c, qb_c;
  blkc u_c (.ca(clk), .blkc_protectlib_clock_low(late), .qa(qa_c), .qb(qb_c));

  initial begin
    #0;
    $display("after #0");
  end

  initial begin
    #2;
    repeat (20) begin
      #10;
      `checkh(qb_x, qa_x - 7'h1);
      `checkh(qb_y, qa_y - 7'h1);
      `checkh(qb_c, qa_c - 7'h1);
      `checkh(qa_o, qa_x);
    end
    `checkh(qa_x, 7'd20);
    `checkh(qa_y, 7'd20);
    `checkh(qa_c, 7'd20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
