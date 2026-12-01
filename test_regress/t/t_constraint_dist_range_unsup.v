// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilator lint_off WIDTHEXPAND
class C;
  rand bit [7:0] n;
  bit [99:0] lo = 5;
  constraint c_n {n dist {[lo : 20] :/ 1};}
endclass

module t;
  initial begin
    automatic C c = new;
    void'(c.randomize());
  end
endmodule
