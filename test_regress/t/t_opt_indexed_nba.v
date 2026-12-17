// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Processes that each update their own bit of vectors, when an index is that of the bit, behave as
// if one process wrote at the index

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Two vectors of 256 bits, with an asynchronous reset and three writers in order of priority
module sub (
    input clk,
    input arst_n,
    input en0,
    input [7:0] idx0,
    input en1,
    input d,
    input [7:0] idx1,
    input en2,
    input [7:0] idx2,
    output logic [255:0] q0,
    output logic [255:0] q1
);
  /*verilator hier_block*/
  for (genvar i = 0; i < 256; ++i) begin : gen_a
    always_ff @(posedge clk, negedge arst_n) begin
      if (!arst_n) begin
        q0[i] <= 1'b0;
        q1[i] <= 1'b0;
      end
      else begin
        if (en0 && idx0 == 8'(i)) q0[i] <= 1'b0;
        else if (en1 && idx1 == 8'(i)) q0[i] <= d;
        if ((en0 && idx0 == 8'(i)) || (en1 && idx1 == 8'(i))) q1[i] <= 1'b1;
        else if (en2 && idx2 == 8'(i)) q1[i] <= 1'b0;
      end
    end
  end
endmodule

module t (
    input clk
);

  int cyc = 0;
  logic [63:0] rnd = 64'h0123_4567_89ab_cdef;
  logic arst_n = 1'b0;

  // Few indices, so that they often coincide
  wire [7:0] idx0 = {rnd[60:59], 5'd3, rnd[58]};
  wire [7:0] idx1 = {rnd[57:56], 5'd3, rnd[55]};
  wire [7:0] idx2 = {rnd[54:53], 5'd3, rnd[52]};
  wire en0 = rnd[51:50] == 0;
  wire en1 = rnd[49];
  wire en2 = rnd[48];
  wire d = rnd[47];
  wire [255:0] q0, q1;
  sub sub (.*);

  // 64 bits, with a synchronous reset and an index within a wider vector
  logic [63:0] q2;
  wire [15:0] word = rnd[46:31];
  wire en3 = rnd[30:28] == 0;
  wire clr2 = cyc % 32 == 9;
  for (genvar j = 0; j < 64; ++j) begin : gen_b
    always_ff @(posedge clk) begin
      if (clr2) q2[j] <= 1'b0;
      else if (en3 && word[9:4] == 6'(j)) q2[j] <= 1'b1;
      else if (word[0] && word[9:4] == 6'(j)) q2[j] <= word[15];
    end
  end

  // 128 bits, of which the last of two ifs wins
  logic [127:0] q3;
  wire en4 = cyc % 64 > 5;
  wire [6:0] idx3 = {rnd[27:26], 3'd2, rnd[25:24]};
  wire [6:0] idx4 = {rnd[23:22], 3'd2, rnd[21:20]};
  wire en5 = rnd[19];
  wire en6 = rnd[18:17] == 0;
  for (genvar k = 0; k < 128; ++k) begin : gen_c
    always_ff @(posedge clk) begin
      if (en4) begin
        if (en6 && idx4 == 7'(k)) q3[k] <= 1'b0;
        if (en5 && idx3 == 7'(k)) q3[k] <= !d;
      end
      else q3[k] <= 1'b0;
    end
  end

  // The same in one process each, which writes from the lowest priority on
  logic m0[256];
  logic m1[256];
  logic m2[64];
  logic m3[128];
  int n01 = 0;
  int n12 = 0;
  int n3 = 0;
  int n56 = 0;
  always @(posedge clk, negedge arst_n) begin
    if (!arst_n) begin
      foreach (m0[p]) begin
        m0[p] <= 1'b0;
        m1[p] <= 1'b0;
      end
    end
    else begin
      if (en2) m1[idx2] <= 1'b0;
      if (en1) begin
        m0[idx1] <= d;
        m1[idx1] <= 1'b1;
      end
      if (en0) begin
        m0[idx0] <= 1'b0;
        m1[idx0] <= 1'b1;
      end
      if (en0 && en1 && d && idx0 == idx1) ++n01;
      if (en1 && en2 && idx2 == idx1) ++n12;
    end
  end
  always @(posedge clk) begin
    if (word[0]) m2[word[9:4]] <= word[15];
    if (en3) m2[word[9:4]] <= 1'b1;
    if (en3 && word[0] && !word[15]) ++n3;
    if (clr2) foreach (m2[f]) m2[f] <= 1'b0;
  end

  always @(posedge clk) begin
    if (en6) m3[idx4] <= 1'b0;
    if (en5) m3[idx3] <= !d;
    if (en6 && en5 && !d && idx3 == idx4 && en4) ++n56;
    if (!en4) foreach (m3[s]) m3[s] <= 1'b0;
  end

  int ones = 0;
  always @(negedge clk) begin
    if (cyc > 10) begin
      foreach (m0[p]) begin
        `checkh(q0[p], m0[p]);
        `checkh(q1[p], m1[p]);
      end
      foreach (m2[f]) `checkh(q2[f], m2[f]);
      foreach (m3[s]) `checkh(q3[s], m3[s]);
      ones += $countones(q2) + $countones(q0);
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    rnd <= {rnd[31:0], rnd[63:32]} * 64'd6364136223846793005 + 64'd1442695040888963407;
    arst_n <= cyc % 100 != 0;
    if (cyc == 400) begin
      if (n01 == 0 || n12 == 0 || n3 == 0 || n56 == 0 || ones == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
