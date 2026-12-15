// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input int q[$],
    input int d[],
    input int a[string],
    output int o
);
  assign o = q.size() + d.size() + a.size();
endmodule

// A null is only assignable to a class handle, chandle, event or virtual interface (6.7)
module t;
  int o;
  sub u (
      .q(null),  // <--- Error: not assignable
      .d(null),  // <--- Error: not assignable
      .a(null),  // <--- Error: not assignable
      .o(o)
  );
endmodule
