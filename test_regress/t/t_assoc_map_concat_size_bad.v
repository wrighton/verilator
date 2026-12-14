// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An associative map() result in a concatenation copied to a fixed-size array gives as many
// elements as it has entries, so the size is checked at run time (IEEE 1800-2023 10.10)
module t;
  int a[int];
  int f[3];

  initial begin
    a = '{2: 20, 1: 10};
    f = {a.map with (item + 1)};
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
