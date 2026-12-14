// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The element of an array method 'with' clause, in a 'randomize() with' in the clause
class C;
  rand int v;
endclass

module t;
  C c = new;
  int q[$] = '{1, 2, 3};
  int r;
  initial r = q.sum() with (int'(c.randomize() with {v == item;}));
endmodule
