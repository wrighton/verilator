// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The simulation ends in some of the hierarchical blocks, while several threads evaluate them

`ifdef WORKERS
`define MID_HIER_BLOCK
`else
`define MID_HIER_BLOCK /*verilator hier_block*/
`endif

module t (
    input clk
);
  int cyc = 0;
  logic [31:0] out[4];
  logic [31:0] out_q[4];

  always_ff @(posedge clk) begin
    cyc <= cyc + 1;
    out_q <= out;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  for (genvar i = 0; i < 4; ++i) begin : gen_mid
    Mid #(i) mid (
        .clk,
        .cyc,
        .in(out_q[(i+1)%4]),
        .out(out[i])
    );
  end
endmodule

module Mid #(
    parameter int ID
) (
    input clk,
    input int cyc,
    input logic [31:0] in,
    output logic [31:0] out
);
  `MID_HIER_BLOCK
  Leaf #(ID) leaf (.*);
endmodule

module Leaf #(
    parameter int ID
) (
    input clk,
    input int cyc,
    input logic [31:0] in,
    output logic [31:0] out
);
  /*verilator hier_block*/
  logic [31:0] state[32];
  int blocks = 0;  // Blocks to end the simulation in, a bit for each
  string how = "";

  initial begin
    void'($value$plusargs("blocks=%d", blocks));
    void'($value$plusargs("how=%s", how));
    foreach (state[i]) state[i] = i + ID;
    out = 0;
  end

  for (genvar i = 0; i < 32; ++i) begin : gen_state
    always @(posedge clk) state[i] <= state[(i+1)%32] * 32'd1664525 + (in ^ state[(i+7)%32]);
  end
  always @(posedge clk) out <= state[0];

  always_ff @(posedge clk) begin
    if (cyc == 5 && blocks[ID]) begin
      $display("Block %0d ends", ID);
      if (how == "stop") $stop;
      if (how == "fatal") $fatal(1, "Fatal in block %0d", ID);
      if (how == "assert") assert (cyc != 5) else $error("Failed in block %0d", ID);
      $display("Block %0d after", ID);
    end
    if (cyc == 5 && !blocks[ID]) $display("Block %0d goes on", ID);
  end
endmodule
