// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input int q[$]
);
endmodule

module t;
  int a[int];
  int w[*];
  int s[string];
  int qi[$];
  bit [7:0] q8[$];
  bit [6:0] q7[$];

  function automatic void f(int q[$]);
  endfunction

  sub u_sub (.q(a.map with (item)));

  // A map result keeps the index type and keys (IEEE 1800-2023 7.12.5)
  // and has elements of the type of its with expression
  initial begin
    qi = a.map with (item);
    qi = w.map with (item);
    s = a.map with (item);
    s = w.map with (item);
    q7 = q7.map with (item + 1);
    q7 = q8.map with (item);
    f(a.map with (item));
  end
endmodule
