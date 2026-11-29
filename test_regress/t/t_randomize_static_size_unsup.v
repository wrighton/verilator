// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// A member of a rand member object, constrained by the class holding the object only, in a class
// whose randomize() also solves the size of a static rand array of another class

package p;
  class E;
    static rand bit [6:0] bag[$];
    static rand bit [6:0] dyn[];
    int n;
    rand bit [6:0] leaf;
    constraint c {
      bag.size() == 1 + n;
      dyn.size() == 6 - (1 + n);
      foreach (bag[i]) bag[i] == 7'(13 + i);
      foreach (dyn[i]) dyn[i] == 7'(71 + i);
    }
  endclass
endpackage

package q;
  class E;
    static rand bit [6:0] bag[$];
    static rand bit [6:0] dyn[];
    int n;
    rand bit [6:0] leaf;
    constraint c {
      bag.size() == 2 + n;
      dyn.size() == 6 - (2 + n);
      foreach (bag[i]) bag[i] == 7'(13 + i);
      foreach (dyn[i]) dyn[i] == 7'(71 + i);
    }
  endclass
endpackage

class H;
  rand p::E p0, p1;
  rand q::E q0, q1;
  constraint own {
    p0.leaf == 7'd27;
    q0.leaf == 7'd39;
  }
  function new;
    p0 = new;
    p1 = new;
    q0 = new;
    q1 = new;
  endfunction
endclass

module t;
  initial begin
    automatic H h = new;
    int randomize_result;
    for (int n = 0; n < 12; ++n) begin
      h.p0.n = n % 3;
      h.p1.n = n % 3;
      h.q0.n = n % 3;
      h.q1.n = n % 3;
      if (n % 2 == 0) randomize_result = h.randomize();
      else randomize_result = h.randomize() with {p0.leaf < 7'd45;};
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
