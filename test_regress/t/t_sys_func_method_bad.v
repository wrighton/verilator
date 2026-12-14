// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int n;
  string s = "xy";

  function automatic int count(int x);
    return x;
  endfunction

  initial begin
    n = s.$sformatf("%0d", count(1)).len();  // <--- Error: system function as a method
  end
endmodule
