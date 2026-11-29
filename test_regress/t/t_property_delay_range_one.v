// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cycle delay range of one count, ##[m:m], is the cycle delay ##m (IEEE 1800-2023 16.9.2):
// each row is checked tick by tick against the same property written with ##m
module t (
    input clk
);
  localparam int CYCLES = 200;
  localparam int ROWS = 11;
  localparam int P = 2;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] || crc[1];
  wire b = crc[4];
  wire c = crc[8] || crc[9];

  int passes[2][ROWS][CYCLES];
  int fails[2][ROWS][CYCLES];

  // Ranged and fixed forms of each row; failures and passes on each tick must be equal
`define ROW(r, rangep, fixedp) \
  assert property (@(posedge clk) rangep) passes[0][r][$sampled(cyc)]++; \
  else fails[0][r][$sampled(cyc)]++; \
  assert property (@(posedge clk) fixedp) passes[1][r][$sampled(cyc)]++; \
  else fails[1][r][$sampled(cyc)]++;

  // A leading delay of an antecedent
  `ROW(0, (##[2:2] b) |-> c, (##2 b) |-> c)
  `ROW(1, (##[1:1] b) |=> c, (##1 b) |=> c)
  // After the first element of an antecedent
  `ROW(2, (a ##[2:2] b) |-> c, (a ##2 b) |-> c)
  `ROW(3, a |-> b ##[0:0] c, a |-> b ##0 c)
  // In a consequent, and in a sequence property
  `ROW(4, a |-> ##[1:1] b ##[2:2] c, a |-> ##1 b ##2 c)
  `ROW(5, a ##[3:3] b, a ##3 b)
  // Both forms in one antecedent
  `ROW(6, (a ##[1:1] b ##1 a) |-> c, (a ##1 b ##1 a) |-> c)
  `ROW(7, (a ##[2:2] b) |-> ##[1:2] c, (a ##2 b) |-> ##[1:2] c)
  // Equal bounds of different widths and signs, and a parameter
  `ROW(8, (##[2'b10:8'sd2] b) |-> c, (##2 b) |-> c)
  `ROW(9, (a ##[32'd3:3] b) |-> c, (a ##3 b) |-> c)
  `ROW(10, (##[P:2] b) |=> c, (##2 b) |=> c)

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES) begin
      for (int r = 0; r < ROWS; ++r) begin
        for (int t = 0; t < CYCLES; ++t) begin
          if (passes[0][r][t] != passes[1][r][t] || fails[0][r][t] != fails[1][r][t]) begin
            $write("row %0d tick %0d\n", r, t);
            `checkd(passes[0][r][t], passes[1][r][t]);
            `checkd(fails[0][r][t], fails[1][r][t]);
          end
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
