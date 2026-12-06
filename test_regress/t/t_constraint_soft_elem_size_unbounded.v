// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A soft constraint leaving the size of an element unbounded above, so the size solved is
// first over the limit, kept by the size the element then takes
class Unbounded;
  rand int qq[2][$];
  constraint size_c {
    soft qq[0].size() != 0;
    qq[1].size() == 1;
  }
endclass

// Of a size bounded only below
class Above;
  rand int qq[2][$];
  constraint size_c {soft qq[0].size() > 5;}
endclass

// Of a hard constraint the soft constraint conflicts with, so dropped
class HardWins;
  rand int qq[2][$];
  constraint size_c {
    qq[0].size() < 1;
    soft qq[0].size() != 0;
  }
endclass

// With other soft constraints and a dist, all kept as the setup is made again in place: x is
// 3, y is 2 and the size is not 0
class Several;
  rand int qq[2][$];
  rand bit [3:0] x, y;
  constraint size_c {
    soft x == 3;
    y dist {
      1 := 1,
      2 := 1
    };
    soft qq[0].size() != 0;
    soft y == 2;
  }
endclass

// Of variables solved in phases, by solve before
class Phased;
  rand int qq[2][$];
  rand bit [6:0] a, b;
  constraint size_c {
    soft qq[0].size() != 0;
    solve a before b;
    a + b == 7'd19;
  }
endclass

// Under a condition a randomize() with sets
class Modes;
  rand int qq[2][$];
  rand bit [1:0] mode;
  constraint size_c {
    if (mode == 0) soft qq[0].size() != 0;
    if (mode == 1) soft qq[0].size() > 5;
  }
endclass

module t;
  initial begin
    automatic Unbounded u = new;
    automatic Above a = new;
    automatic HardWins h = new;
    automatic Several s = new;
    automatic Phased p = new;
    automatic Modes m = new;
    automatic int randomize_result;
    randomize_result = u.randomize();
    `checkd(randomize_result, 1);
    `checkd(u.qq[0].size() != 0, 1'b1);
    `checkd(u.qq[1].size(), 1);
    u.qq[0] = '{0, 1, 0};
    randomize_result = u.randomize();
    `checkd(randomize_result, 1);
    `checkd(u.qq[0].size() != 0, 1'b1);
    randomize_result = a.randomize();
    `checkd(randomize_result, 1);
    `checkd(a.qq[0].size() > 5, 1'b1);
    randomize_result = h.randomize();
    `checkd(randomize_result, 1);
    `checkd(h.qq[0].size(), 0);
    randomize_result = s.randomize();
    `checkd(randomize_result, 1);
    `checkd(s.qq[0].size() != 0, 1'b1);
    `checkd(s.x, 3);
    `checkd(s.y, 2);
    randomize_result = p.randomize();
    `checkd(randomize_result, 1);
    `checkd(p.qq[0].size() != 0, 1'b1);
    `checkd(p.a + p.b, 7'd19);
    randomize_result = m.randomize() with {mode == 0;};
    `checkd(randomize_result, 1);
    `checkd(m.qq[0].size() != 0, 1'b1);
    m.qq[0] = '{};
    randomize_result = m.randomize() with {mode == 1;};
    `checkd(randomize_result, 1);
    `checkd(m.qq[0].size() > 5, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
