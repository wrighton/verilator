// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  rand int m_x;
  constraint c_x {m_x < 5;}
endclass

class Ctl;
  rand int m_y;
  constraint c_y {m_y < 5;}
endclass

module t;
  int res;
  Item item = new;
  int last_arg = -1;

  function automatic Item get_item(int arg);
    last_arg = arg;
    return item;
  endfunction

  // Test: mode getters as arguments of a call in the receiver of a mode setter
  initial begin
    static Ctl ctl = new;
    get_item(ctl.m_y.rand_mode()).m_x.rand_mode(0);
    `checkd(last_arg, 1);
    `checkd(item.m_x.rand_mode(), 0);
    ctl.c_y.constraint_mode(0);
    get_item(ctl.c_y.constraint_mode()).c_x.constraint_mode(0);
    `checkd(last_arg, 0);
    `checkd(item.c_x.constraint_mode(), 0);
    item.m_x = 77;
    res = item.randomize();
    `checkd(res, 1);
    `checkd(item.m_x, 77);
    // Test: randomize() as an argument of a call in the receiver of a member select
    ctl.c_y.constraint_mode(1);
    ctl.m_y = 100;
    last_arg = -1;
    res = get_item(ctl.randomize() with {m_y == 3;}).m_x;
    `checkd(res, 77);
    `checkd(last_arg, 1);
    `checkd(ctl.m_y, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
