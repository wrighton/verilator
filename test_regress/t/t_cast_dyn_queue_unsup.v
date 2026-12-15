// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef int q_t[$];
  typedef int d_t[];

  initial begin
    int d[];
    int q[$];
    q = q_t'(d);
    d = d_t'(q);
  end
endmodule
