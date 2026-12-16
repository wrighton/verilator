// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A queue or dynamic array whose rows are fixed-size arrays of another range, spliced into a
// fixed-size array, a queue or a dynamic array, gives each row by position, left to right
// (IEEE 1800-2023 7.6, 10.10)

module t;
  typedef int r01_t[0:1];
  typedef int r02_t[0:2];
  int d01[][0:1];
  r01_t q01[$];
  int d02[][0:2];
  int f10[0:0][1:0];
  int f20[0:2][2:0];
  r01_t e;

  initial begin
    d01 = new[1];
    d01[0][0] = 1;
    d01[0][1] = 2;
    f10 = {d01};
    `checkh(f10[0][1], 1);
    `checkh(f10[0][0], 2);

    e[0] = 3;
    e[1] = 4;
    q01.push_back(e);
    f10 = {q01};
    `checkh(f10[0][1], 3);
    `checkh(f10[0][0], 4);

    d02 = new[2];
    foreach (d02[i, j]) d02[i][j] = i * 10 + j;
    f20 = {d02, r02_t'{7, 8, 9}};
    `checkh(f20[0][2], 0);
    `checkh(f20[0][0], 2);
    `checkh(f20[1][2], 10);
    `checkh(f20[1][0], 12);
    `checkh(f20[2][2], 7);
  end

  // The same into a queue or dynamic array, beside a fixed-size array, with rows of rows, and
  // with string elements
  initial begin
    int rows[][0:1];
    int fixedRows[0:0][0:1];
    int tq[$][1:0];
    int td[][1:0];
    int f2[0:1][1:0];
    int deep[][0:1][0:2];
    int fBoth[0:0][1:0][2:0];
    int fOuter[0:0][1:0][0:2];
    int fInner[0:0][0:1][2:0];
    string strs[][0:1];
    string fStrs[0:0][1:0];
    rows = new[2];
    foreach (rows[i, j]) rows[i][j] = i * 10 + j;
    tq = {rows};
    `checkh(tq[0][1], 0);
    `checkh(tq[0][0], 1);
    `checkh(tq[1][1], 10);
    td = {rows};
    `checkh(td[1][0], 11);
    fixedRows[0][0] = 5;
    fixedRows[0][1] = 6;
    rows = new[1];
    rows[0][0] = 7;
    rows[0][1] = 8;
    f2 = {fixedRows, rows};
    `checkh(f2[0][1], 5);
    `checkh(f2[1][1], 7);
    `checkh(f2[1][0], 8);
    deep = new[1];
    foreach (deep[i, j, k]) deep[i][j][k] = j * 10 + k + 1;
    fBoth = {deep};
    fOuter = {deep};
    fInner = {deep};
    foreach (deep[0][j, k]) begin
      `checkh(fBoth[0][1-j][2-k], deep[0][j][k]);
      `checkh(fOuter[0][1-j][k], deep[0][j][k]);
      `checkh(fInner[0][j][2-k], deep[0][j][k]);
    end
    strs = new[1];
    strs[0][0] = "a";
    strs[0][1] = "b";
    fStrs = {strs};
    `checks(fStrs[0][1], "a");
    `checks(fStrs[0][0], "b");
  end

  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
