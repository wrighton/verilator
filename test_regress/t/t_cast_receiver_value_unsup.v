// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef int q_t[$];

  // A method on a cast converting its operand, solved in a constraint
  class C;
    rand int x;
    constraint c {q_t'(x).sum() == 7;}
  endclass

  initial begin
    C h;
    h = new;
    void'(h.randomize());
  end
endmodule
