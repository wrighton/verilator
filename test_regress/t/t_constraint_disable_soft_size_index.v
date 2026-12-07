// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Soft constraints reading the size of an array, one a variable twice, 'disable soft's of other
// variables, and one of a variable before the soft constraint it does not remove

class C;
  rand bit [3:0] q[$];
  rand bit a, b, c, d, e;
  constraint disable_e_c {disable soft e;}
  constraint a_c {soft (q.size() != 3 && a && a);}
  constraint b_c {soft (q.size() != 4 && b);}
  constraint e_c {soft (q.size() != 5 && e);}
  constraint disable_c {
    disable soft c;
    disable soft d;
    disable soft a;
  }
endclass

module t;
  initial begin
    automatic C obj = new;
    automatic int ok = obj.randomize();
    $finish;
  end
endmodule
