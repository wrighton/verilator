// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
endclass

module t;
  Cls h;
  Cls h2;
  bit [7:0] y;
  bit b;
  int i;

  initial begin
    // An object handle is no operand of a bitwise operator (IEEE 1800-2023 8.4)
    y = 8'hff ^ h;
    y = h & 8'h01;
    y = h | h2;
    y = h ~^ 8'h0f;
    y = ~h;
    b = |h;
    h &= 1;
    h |= 1;
    h ^= 1;
    if (h ^ h2) i = 3;
    // Nor of an arithmetic or shift operator (IEEE 1800-2023 8.4)
    y = h + 8'h01;
    y = 8'h01 - h;
    y = h * 2;
    y = h / 2;
    y = h % 2;
    y = h ** 2;
    y = 2 ** h;
    y = -h;
    y = h << 1;
    y = h >>> 1;
    h += 1;
    h++;
    if (h ** 2) i = 4;
    // Equality, the conditional operator, a condition and assignment are legal
    if (h == h2 || h != null || h === h2 || h !== null) i = 1;
    h = (h != null) ? h : h2;
    if (h) i = 2;
  end
endmodule
