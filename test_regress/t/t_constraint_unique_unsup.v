// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 BRDR LIFE
// SPDX-License-Identifier: CC0-1.0

class Sub;
  rand bit [3:0] r[4];
endclass

class E;
  rand Sub sub;
  function new();
    sub = new;
  endfunction
endclass

class C;
  // The array of a member object of an object of an array
  rand E objs[2];
  constraint elem_member {unique {objs[1].sub.r};}
  function new();
    foreach (objs[k]) objs[k] = new;
  endfunction
endclass

module t;
  initial begin
    automatic C c = new;
    void'(c.randomize());
  end
endmodule
