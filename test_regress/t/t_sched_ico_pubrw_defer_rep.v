// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    output int y
);
  int x  /*verilator public_flat_rw*/ = 1;
  int q = 0;
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    q <= (cyc >= 2 && cyc < 4) ? 2 : 0;
  end
  // A deferred assertion of a public variable and of a variable written by clocked logic, so
  // also in the 'nba' region: failing there, then passing there
  always_comb begin
    y = x ^ q;
    assert final ($onehot(x ^ q))
    else $error("x ^ q is %0d", x ^ q);
  end
endmodule
