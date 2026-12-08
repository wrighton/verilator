// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The pass statement of a deferred cover is checked under --no-assert too

module t (
    input clk
);
  int n = 0;

  function void out_action(output int o);
    o = 1;
  endfunction
  function automatic void ref_action(ref int r);
    r = 1;
  endfunction
  function void inout_action(inout int x);
    ++x;
  endfunction

  always @(posedge clk) begin
    automatic int arg = 0;
    cover #0 (n == 0) out_action(n);
    cover final (n == 0) out_action(n);
    cover #0 (n == 0) ref_action(arg);
    cover #0 (n == 0) inout_action(n);
    cover final (n == 0) inout_action(n);
  end
endmodule
