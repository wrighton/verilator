// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by a blocking assignment in an always procedure overlapping what a clocked
// nonblocking assignment updates, and by a nonblocking assignment in an 'always @*',
// 'always_comb' or 'always_latch', which is executed as a blocking assignment, to an overlapping
// part: reported as before, with COMBDLY and LATCHDLY waived in each way
module t (
    input clk,
    input logic [3:0] a,
    input logic [1:0] b,
    input logic [1:0] d,
    input logic en,
    output logic [3:0] v,
    output logic [3:0] w,
    output logic [3:0] u
);

  always @(a) v[3:0] = a;
  /* verilator lint_off COMBDLY */
  always @* v[3:2] <= b;
  /* verilator lint_on COMBDLY */
  always @(posedge clk) v[1:0] <= d;

  always @(a) w[3:0] = a;
  // COMBDLY waived by t_nba_blkandnblk_multi_dly.vlt
  always_comb w[3:2] <= b;
  always @(posedge clk) w[1:0] <= d;

  always @(a) u[3:0] = a;
  // LATCHDLY waived by -Wno-LATCHDLY
  always_latch if (en) u[3:2] <= b;
  always @(posedge clk) u[1:0] <= d;

endmodule
