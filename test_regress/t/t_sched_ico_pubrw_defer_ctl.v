// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    output int y
);
  int x  /*verilator public_flat_rw*/ = 3;
  int off  /*verilator public_flat_rw*/ = 0;
  int seq;
  import "DPI-C" function void set_assert_on(int on);
  // Input combinational logic changing the assertion controls through C++ code, ordered before
  // the deferred assertion below, which reads what it writes
  always_comb begin
    set_assert_on(off == 0 ? 1 : 0);
    seq = off;
  end
  always_comb begin
    y = x + seq;
    assert final ($onehot(x) || seq == 99)
    else $error("x is %0d", x);
  end
endmodule
