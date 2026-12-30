// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic [31:0] tab[4];
  logic [3:0][31:0] ptab;
  logic [31:0] u2[2][2];
  logic [1:0][1:0][31:0] p2;
  logic [1:0] k;
  int i;

  // Every element takes the selected value, not its index
`define check_all(value, exp) \
  u2 = '{default: value}; \
  foreach (u2[a, b]) `checkh(u2[a][b], exp); \
  p2 = '{default: value}; \
  `checkh(p2, {4{exp}});

  initial begin
    foreach (tab[j]) tab[j] = 32'h1111_0000 + 32'(j);
    ptab = {32'h2222_0003, 32'h2222_0002, 32'h2222_0001, 32'h2222_0000};
    k = 2'd3;
    i = 5;

    `check_all(tab[int'(k)], 32'h1111_0003)
    `check_all(tab[i%4], 32'h1111_0001)
    `check_all(tab[i/2], 32'h1111_0002)
    `check_all(ptab[int'(k)], 32'h2222_0003)
    `check_all(ptab[i%3], 32'h2222_0002)

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
