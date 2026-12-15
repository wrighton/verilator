// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Item;
  rand int m_x;
  constraint c_x {m_x < 5;}
endclass

class Ctl;
  rand int m_y;
  constraint c_y {m_y < 5;}
endclass

module t;
  Item item = new;

  function automatic Item get_item(int arg);
    return item;
  endfunction

  initial begin
    static Ctl ctl = new;
    static int v;
    // Bad: mode setters used as values
    get_item(ctl.rand_mode(1)).m_x.rand_mode(0);
    v = get_item(ctl.m_y.rand_mode(0)).m_x;
    get_item(ctl.constraint_mode(1)).c_x.constraint_mode(0);
    v = get_item(ctl.c_y.constraint_mode(0)).m_x;
  end
endmodule
