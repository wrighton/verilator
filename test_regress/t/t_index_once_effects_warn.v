// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The index of an increment or compound assignment saved in a temporary warns as in its select

module t;
  int a[4];
  logic [63:0] w64;
  logic [15:0] b16;
  logic [7:0] b8;
  int n;
  function automatic int f(int x);
    n++;
    return x;
  endfunction
  function automatic logic [3:0] f4(logic [3:0] x);
    n++;
    return x;
  endfunction
  initial begin
    w64 = 1;
    b16 = 1;
    b8 = 1;
    a[f(w64)]++;
    a[f4(b16)] += 2;
    a[(f(1)==1)?b8 : b16]++;
    a[f(3)+1] += 2;
  end
endmodule
