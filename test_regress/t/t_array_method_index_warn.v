// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// item.index of an array of any low bound warns as an int in a wider context
module t;
  int z[4];
  int n[-2:1];
  initial begin
    $display("%p", z.find_index with (item.index == 64'd2));
    $display("%p", n.find_index with (item.index == 64'd2));
    $display("%p", z.find_index with (item.index * 64'h1_0000_0000 == 64'h2_0000_0000));
    $display("%p", n.find_index with (item.index * 64'h1_0000_0000 == 64'h2_0000_0000));
  end
endmodule
