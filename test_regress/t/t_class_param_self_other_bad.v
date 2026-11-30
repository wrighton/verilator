// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class C #(
    int W = 5
);
  typedef enum {
    A,
    B
  } T;
  typedef C#(9) O;
  T x;
  O::T z;
  function void copy();
    x = z;  // Bad: the enum type of another specialization
  endfunction
endclass

module t;
  C #(13) c = new;
endmodule
