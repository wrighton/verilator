// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A sequence 'and' (IEEE 1800-2023 16.9.5) of an operand with a ranged cycle delay (16.7)
// ending in a subroutine call match item (16.11), followed by a later sequence element, so not
// at the end of the property: legal, but its automaton running the match items cannot be built
// (unsupported)

module t (
    input clk,
    input a,
    input b,
    input c,
    input d
);
  int calls = 0;
  function automatic void f();
    ++calls;
  endfunction

  // verilator lint_off SIDEEFFECT
  assert property (@(posedge clk) ((a ##[1:2] (b, f())) and c) ##1 d);
  // verilator lint_on SIDEEFFECT
endmodule
