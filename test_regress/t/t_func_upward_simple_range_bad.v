// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function of a module above is not a constant function call (IEEE 1800-2023 13.4.3)
module range_leaf;
  logic [f(3):0] x;
endmodule
module range_top;
  function automatic int f(int v);
    return v + 1;
  endfunction
  range_leaf l ();
endmodule

module t;
  range_top r ();
endmodule
