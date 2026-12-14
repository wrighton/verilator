// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int w[*];
  int wk[*];
  int q[$];

  initial begin
    w[3] = 7;
    // A map() result of a wildcard associative array is supported only as its values
    q = {w.map with (item)};
    wk = w.map with (item);
    $display("%0d %0d", q.size(), wk[3]);
  end
endmodule
