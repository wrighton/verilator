// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An 'always @*' with a deferred assertion reading what it writes stays a reported cycle
module t;
  logic a = 0;
  logic q = 0;
  int reports;
  function automatic void report();
    ++reports;
  endfunction
  always @* begin
    q = !q;
    assert #0 (a == q)
    else report();
  end
endmodule
