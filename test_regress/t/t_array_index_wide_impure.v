// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element wider than 64 bits, at an index that might be out of range before one with a side
// effect
module t;
  bit [99:0] arr[2][3];
  bit [99:0] arr3[2][3][3];
  bit [99:0] left[3];
  bit [99:0] right[3];
  bit [99:0] result[3];
  bit [99:0] value;
  int q[$];
  int indices[$] = '{0, 1, 2, 3, 7};  // So indices are not known when compiling
  int index;

  initial begin
    foreach (arr[i, j]) arr[i][j] = {10'(10 * i + j), 90'(i + j)};
    foreach (arr3[i, j, k]) arr3[i][j][k] = 100'(100 * i + 10 * j + k);
    foreach (left[i]) left[i] = 100'(i + 1);
    foreach (right[i]) right[i] = 100'(i + 5);
    q = '{2, 1, 3, 0, 2, 1};
    for (int i = 0; i < 4; ++i) begin
      index = indices[i];
      value = arr[index][q.pop_front()];
      // The last index is out of range with 'i' 2, and the first one with 2 and 3
      `checkh(value, i < 2 ? {10'(i == 0 ? 2 : 11), 90'd2} : 0);
      `checkh(q.size(), 5 - i);
    end
    index = indices[1];
    value = arr3[index][index+1][q.pop_front()] + 1;
    `checkh(value, 123);
    index = indices[4];
    value = ~arr3[1][index][q.pop_front()];
    `checkh(value, '1);
    `checkh(q.size(), 0);

    // Arrays of these chosen as a whole
    for (int i = 0; i < 2; ++i) begin
      index = indices[i];
      result = index == 0 ? left : right;
      foreach (result[j]) `checkh(result[j], 100'(4 * i + j + 1));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
