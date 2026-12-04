// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An item under a guard, ignored as an operator in it is not supported, that reads an element
// of a non-integral type at a random index of an array not randomized

class Item;
  int v;
endclass

class C;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  rand bit [3:0] x;
  rand bit [3:0] y;
  bit en;
  // verilator lint_off CONSTRAINTIGN
  constraint c {
    if (en) {
      (a[k] == h) || (x ** y == 4'd1);
    }
  }
  // verilator lint_on CONSTRAINTIGN
endclass

module t;
  initial begin
    automatic C c = new;
    void'(c.randomize());
    $finish;
  end
endmodule
