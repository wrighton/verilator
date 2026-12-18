// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Subroutine call match items in a consecutive repetition run at each
// repetition of each attempt (IEEE 1800-2023 16.9.2, 16.11)
module t (
    input clk,
    input a,
    input b
);

  int n = 0;
  function void inc();
    n++;
  endfunction

  cover property (@(posedge clk) (a, inc())[*2]);
  cover property (@(posedge clk) (a, inc())[*1:2] ##1 b);
  cover property (@(posedge clk) (a, inc())[+] ##1 b);
  assert property (@(posedge clk) a |-> (b, inc())[*2]);
  always @(posedge clk) cover property ((a, inc())[*2]);

  // Not calls with side effects
  function void nop();
  endfunction
  // verilator lint_off SIDEEFFECT
  property p_assign;
    int x;
    (a, x = 1)[*2] |-> x == 1;
  endproperty
  cover property (@(posedge clk) (a, nop())[*2]);
  assert property (@(posedge clk) p_assign);
  // verilator lint_on SIDEEFFECT

endmodule
