// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Multi-dimensional rand arrays a conditional's branches target other than in a row chain
// (see t_randomize_spread_row), or read as a row, stay whole: each its own class, as a
// randomizer declaring an array whole keeps whole those of every class it solves.
// Of a selector by the column
class Col;
  rand bit [1:0] sel[8];
  rand int a[5][8];
  constraint c {
    foreach (a[i, j]) {
      if (sel[j] == 0) a[i][j] inside {[0 : 9]};
      else a[i][j] inside {[100 : 109]};
    }
  }
  function void check();
    foreach (a[i, j]) if ((a[i][j] inside {[0 : 9]}) != (sel[j] == 0) || !(a[i][j] inside {[0 : 9], [100 : 109]})) $stop;
  endfunction
endclass

// Of a scalar selector
class Scalar;
  rand bit [1:0] mode;
  rand int a[5][8];
  constraint c {
    if (mode == 0) {
      foreach (a[i, j]) a[i][j] inside {[0 : 9]};
    } else {
      foreach (a[i, j]) a[i][j] inside {[100 : 109]};
    }
  }
  function void check();
    foreach (a[i, j]) if ((a[i][j] inside {[0 : 9]}) != (mode == 0) || !(a[i][j] inside {[0 : 9], [100 : 109]})) $stop;
  endfunction
endclass

// Of a branch holding a conditional on another rand variable
class Nested;
  rand bit [1:0] sel[5];
  rand bit flag;
  rand int a[5][8];
  constraint c {
    foreach (a[i, j]) {
      if (sel[i] == 0) {
        if (flag) a[i][j] inside {[0 : 9]};
        else a[i][j] inside {[20 : 29]};
      } else {
        a[i][j] inside {[100 : 109]};
      }
    }
  }
  function void check();
    foreach (a[i, j]) begin
      if (sel[i] != 0 && !(a[i][j] inside {[100 : 109]})) $stop;
      if (sel[i] == 0 && flag && !(a[i][j] inside {[0 : 9]})) $stop;
      if (sel[i] == 0 && !flag && !(a[i][j] inside {[20 : 29]})) $stop;
    end
  endfunction
endclass

// Of targets read together
class Coupled;
  rand bit [1:0] sel[5];
  rand int a[5][8];
  constraint c {
    foreach (a[i, j]) {
      if (sel[i] == 0) a[i][j] inside {[0 : 9]};
      else a[i][j] inside {[100 : 109]};
    }
  }
  constraint c_sum {a[0][0] < a[1][0];}
  function void check();
    foreach (a[i, j]) if ((a[i][j] inside {[0 : 9]}) != (sel[i] == 0) || !(a[i][j] inside {[0 : 9], [100 : 109]})) $stop;
    if (a[0][0] >= a[1][0]) $stop;
  endfunction
endclass

// Of a row read whole
class Row;
  rand bit [7:0] a[4][3];
  constraint c {
    foreach (a[i, j]) a[i][j] inside {[1 : 9]};
    a[1] == a[2];
  }
  function void check();
    foreach (a[i, j]) if (a[i][j] < 1 || a[i][j] > 9) $stop;
    if (a[1] != a[2]) $stop;
  endfunction
endclass

module t;
  initial begin
    automatic Col c = new;
    automatic Scalar s = new;
    automatic Nested n = new;
    automatic Coupled p = new;
    automatic Row r = new;
    for (int k = 0; k < 10; ++k) begin
      if (c.randomize() != 1) $stop;
      c.check();
      if (s.randomize() != 1) $stop;
      s.check();
      if (n.randomize() != 1) $stop;
      n.check();
      if (p.randomize() != 1) $stop;
      p.check();
      if (r.randomize() != 1) $stop;
      r.check();
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
