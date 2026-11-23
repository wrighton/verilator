// DESCRIPTION: Verilator: Scoped assertion controls across hierarchy partitions
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf (
    input bit clk,
    input bit good,
    output bit echoed
);
  /* verilator hier_block */
  always @(posedge clk) begin : checking
    check_good : assert (good) else $error("bad good");
  end
  assign echoed = good;
endmodule

module t (
    input bit clk,
    input bit good,
    output bit echoed
);
  leaf u (.clk, .good, .echoed);
  typedef enum int { ENUM_ZERO = 0 } levels_t;
  initial begin
    $assertoff(0, u);
    $assertoff(0, u.checking.check_good);
    // Scoped zero still reaches the partition.
    $assertoff(ENUM_ZERO, t);
    $assertoff(1, t);  // Does not reach the partition below this scope.
    $assertoff(0);  // Global, including partitions sharing this context.
    $assertoff(ENUM_ZERO);  // Enum zero is also a global context control.
  end
endmodule
