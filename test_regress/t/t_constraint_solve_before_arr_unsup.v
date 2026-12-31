// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Leaf;
  rand int x;
endclass

class Mid;
  rand Leaf leaf = new;
endclass

class Top;
  rand Mid mids[2][2];
  rand Mid assoc[int];
  rand int y;
  constraint c_multi {solve mids[1][0].leaf.x before y;}  // Unsupported: More dimensions
  constraint c_assoc {solve assoc[3].leaf.x before y;}  // Unsupported: Associative array
endclass

module t;
  Top top;
  initial begin
    top = new;
    $display("%0d", top.randomize());
  end
endmodule
