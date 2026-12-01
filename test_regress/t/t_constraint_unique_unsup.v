// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 BRDR LIFE
// SPDX-License-Identifier: CC0-1.0

class M;
  rand bit [3:0] arr[2];
endclass

class C;
  rand bit [3:0] q[$];
  rand bit [3:0] arr[4];
  rand bit [3:0] x;
  rand bit sel;

  constraint sz {q.size() == 3;}
  // A container sized at run time has no element count to guard on
  constraint cond_dyn {
    if (sel) {
      unique {q};
    }
  }
  rand bit [3:0] md[2][2];
  M mo;
  // An array of a member object that is not random
  constraint member_state {unique {mo.arr};}
  // A singular member with an array of arrays
  constraint scalar_vs_multidim {unique {x, md};}
endclass

module t;
  initial begin
    automatic C c = new;
    c.mo = new;
    void'(c.randomize());
  end
endmodule
