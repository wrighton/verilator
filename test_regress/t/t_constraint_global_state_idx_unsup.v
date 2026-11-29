// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cfg;
  bit [1:0] k = 2;
endclass

class Item;
  rand bit [6:0] x;
endclass

class Items;
  rand Item items[3];
  rand Cfg cfg;
  // In the holder's constraints, an index read through a random handle the array is not read
  // through
  constraint c {items[cfg.k].x == 7'd7;}
  function new;
    foreach (items[i]) items[i] = new;
    cfg = new;
  endfunction
endclass

class Holder;
  rand Items its;
  constraint c {its.items[0].x > 7'd100;}
  function new;
    its = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder holder = new;
    void'(holder.randomize());
  end
endmodule
