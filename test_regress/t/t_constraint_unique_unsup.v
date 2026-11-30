// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 BRDR LIFE
// SPDX-License-Identifier: CC0-1.0

class C;
  rand bit [3:0] q[$];
  rand bit sel;

  constraint sz {q.size() == 3;}
  // A container sized at run time has no element count to guard on
  constraint cond_dyn {
    if (sel) {
      unique {q};
    }
  }
endclass

class M;
  rand bit [3:0] a[3];
  rand bit [3:0] m2[2][2];
  rand bit e;
  // Through a handle, an array of the object under a condition, and one of two dimensions
  constraint cond_member {
    if (e) {
      unique {a};
    }
  }
  constraint multi {unique {m2};}
endclass

class H;
  rand M m;
endclass

module t;
  initial begin
    automatic C c = new;
    automatic H h = new;
    void'(c.randomize());
    void'(h.randomize());
  end
endmodule
