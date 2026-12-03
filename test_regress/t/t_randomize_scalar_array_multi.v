// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef bit [6:0] row7_t[3];

// Multi-dimensional rand arrays declared element by element: each element is constrained to
// its own value, which writing back an element to another's place would break
class Shapes;
  rand bit [6:0] desc[7:0][2];
  rand bit [32:0] asc[0:3][0:2];
  rand bit [62:0] off[3:1][-2:1];
  rand bit [3:0][1:0] pk[2][3][2];
  rand row7_t td[4];
  int idx;
  constraint c_desc {foreach (desc[i, j]) desc[i][j] == 7'(i * 2 + j);}
  constraint c_asc {
    foreach (asc[i]) foreach (asc[i][j]) asc[i][j] == 33'h1_0000_0000 + 33'(i * 3 + j);
  }
  constraint c_off {foreach (off[i, j]) off[i][j] == 63'(i * 100 + j + 50);}
  constraint c_pk {foreach (pk[i, j, k]) pk[i][j][k] == 8'(i * 6 + j * 2 + k);}
  constraint c_td {
    foreach (td[i, j]) td[i][j] inside {[0 : 20]};
    td[2][1] == 5;
    td[3][2] == td[2][1] + 1;
  }
endclass

// An element at an index out of range reads as the default value (IEEE 1800-2023 7.4.5)
class Invalid;
  rand bit [7:0] a[4][4];
  int row;
  int col;
  bit on;
  constraint c_row {a[row][1] == 0 || !on;}
  constraint c_col {a[1][col] == 0 || !on;}
  constraint c_dom {foreach (a[i, j]) a[i][j] inside {[1 : 9]};}
endclass

module t;
  initial begin
    automatic Shapes s = new;
    automatic Invalid v = new;
    for (int n = 0; n < 5; ++n) begin
      if (s.randomize() != 1) $stop;
      foreach (s.desc[i, j]) if (s.desc[i][j] != 7'(i * 2 + j)) $stop;
      foreach (s.asc[i, j]) if (s.asc[i][j] != 33'h1_0000_0000 + 33'(i * 3 + j)) $stop;
      foreach (s.off[i, j]) if (s.off[i][j] != 63'(i * 100 + j + 50)) $stop;
      foreach (s.pk[i, j, k]) if (s.pk[i][j][k] != 8'(i * 6 + j * 2 + k)) $stop;
      foreach (s.td[i, j]) if (s.td[i][j] > 20) $stop;
      if (s.td[2][1] != 5 || s.td[3][2] != 6) $stop;
    end
    // In range, the element is never 0; out of range, of either index, it reads 0
    v.on = 1;
    v.row = 1;
    v.col = 2;
    if (v.randomize() != 0) $stop;
    v.row = 4;
    if (v.randomize() != 0) $stop;
    v.col = -1;
    if (v.randomize() != 1) $stop;
    foreach (v.a[i, j]) if (v.a[i][j] < 1 || v.a[i][j] > 9) $stop;
    v.on = 0;
    v.row = 2;
    v.col = 3;
    if (v.randomize() != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
