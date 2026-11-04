// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int q[$];
  int u[1:3];
  initial begin
    // An int index has no members
    $display("%0d", q.sum with (item.index.index));
    $display("%0d", u.sum with (item.index.index));
  end
endmodule
