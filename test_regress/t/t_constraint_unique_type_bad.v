// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class C;
  rand bit [7:0] wide;
  rand bit [3:0] arr[4];
  // Members of a unique constraint are of equivalent types
  constraint scalar_vs_width {unique {wide, arr};}
endclass

module t;
  initial begin
    automatic C c = new;
    void'(c.randomize());
  end
endmodule
