// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int q[$] = '{10, 20, 30};
  int s;
  int o;

  function automatic int fo(input int a, output int b);
    b = a;
    return a;
  endfunction

  // A function with an output argument, in a 'with' clause in a continuous assignment
  assign s = q.sum with (fo(item, o));
endmodule
