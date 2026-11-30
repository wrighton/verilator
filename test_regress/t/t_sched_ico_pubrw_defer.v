// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    output int y
);
  int x  /*verilator public_flat_rw*/ = 1;
  // A deferred assertion of a public variable: reported in each evaluation it fails, as its
  // logic runs in each evaluation without -fico-public-change-detect
  always_comb begin
    y = x + 1;
    assert final ($onehot(x))
    else $error("x is %0d", x);
  end
endmodule
