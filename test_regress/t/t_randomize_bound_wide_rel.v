// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_within(gotv,lov,hiv) do if ((gotv) < (lov) || (gotv) > (hiv)) begin $write("%%Error: %s:%0d:  got=%0d not in [%0d:%0d]\n", `__FILE__,`__LINE__, (gotv), (lov), (hiv)); `stop; end while(0);
// verilog_format: on

// Wide random variables their bounds hold to a few values, related to each other: randomize()
// takes the time of the values the bounds leave them, not of their width, so finishes within the
// CPU limit, and draws each solution with equal probability (IEEE 1800-2023 18.5.9). Bounds that
// are off, under a guard that does not hold, or soft do not hold the variables.

typedef bit [1171:0] wide_t;
localparam wide_t BASE = 1172'h520ad4f6_c4c29603_7fa7f889_bd029567_26b7f9a0_06beb53c_2252e8da_8d83cf1e_a2674870_1f5fe92f_b1ef2def_1e70ab2a_208ca468_6c9743cb_8872fbbd_9e207cbf_fe116a0b_deaf554a_5b0c71a9_555b5e32_17d13293_6985259c_9ed28405_a4dc1970_b5baabd7_0f120297_fe9352e4_74612b3a_08242d05_350e010a_a60e02aa_080f69b8_03a30bc8_1dee2450_a37b997b_d83e60c5_eb5a8;

class Pair;
  rand wide_t x;
  rand wide_t y;
  constraint bound_c {
    x >= BASE;
    x <= BASE + 9;
    y >= BASE;
    y <= BASE + 9;
  }
  constraint order_c {x < y;}
endclass

class SpanPair;
  rand wide_t x;
  rand wide_t y;
  constraint c {
    x >= BASE;
    x < BASE + 65536;
    y >= BASE;
    y < BASE + 65536;
    x < y;
  }
endclass

class TiedPair;
  rand bit [512:0] x;
  rand bit [512:0] y;
  constraint c {
    x < (513'd1 << 256);
    y == x;
  }
endclass

class SoftPair;
  rand wide_t x;
  rand wide_t y;
  constraint c {
    x >= BASE;
    x <= BASE + 9;
    y >= BASE;
    y <= BASE + 9;
    x < y;
    soft y == BASE + 9;
  }
endclass

class Sub;
  rand wide_t x;
  constraint c {
    x >= BASE;
    x <= BASE + 9;
  }
endclass

class SubDerived extends Sub;
  constraint d {x != BASE + 5;}
endclass

class Nested;
  rand Sub s;
  rand wide_t y;
  constraint c {
    y >= BASE;
    y <= BASE + 9;
    s.x < y;
  }
  function new;
    s = new;
  endfunction
endclass

class StateSub;
  rand wide_t x;
  wide_t lo;
  constraint c {
    x >= lo;
    x <= lo + 3;
  }
endclass

class StateSubDerived extends StateSub;
  constraint d {x != lo + 1;}
endclass

localparam wide_t TOP = 1172'h1 << 1100;

class StateNested;
  rand StateSub s;
  rand wide_t y;
  constraint c {
    y >= TOP - 2000;
    y <= TOP + 100;
    s.x < y;
  }
endclass

typedef bit signed [1170:0] swide_t;

class SignedPair;
  rand swide_t a;
  rand swide_t b;
  constraint c {
    a <= -11;
    a >= -20;
    b <= -11;
    b >= -20;
    a < b;
  }
endclass

class Loose;
  rand wide_t x;
  bit en;
  constraint c {
    if (en) {
      x >= BASE;
      x <= BASE + 9;
    }
    soft x >= BASE;
    soft x <= BASE + 9;
  }
endclass

class StateBound;
  rand wide_t x;
  rand wide_t y;
  rand bit [6:0] tag[3];
  rand bit [3:0] none[];
  wide_t lo;
  wide_t hi;
  constraint c {
    x >= lo;
    x <= hi;
    y == x + 1;
    unique {tag};
    foreach (none[i]) none[i] != x[3:0];
  }
endclass

module t;
  initial begin
    // Each of the 45 pairs x < y equally likely: of 1000 draws, the count of each value of x and
    // y (two-sided Bernstein bounds, Bonferroni over 18 cells, delta 1e-6)
    begin
      Pair p;
      int randomize_result;
      int unsigned cx[10];
      int unsigned cy[10];
      localparam int unsigned XLO[10] = '{118, 99, 80, 62, 45, 28, 12, 0, 0, 0};
      localparam int unsigned XHI[10] = '{282, 257, 231, 204, 177, 150, 121, 91, 58, 0};
      localparam int unsigned YLO[10] = '{0, 0, 0, 12, 28, 45, 62, 80, 99, 118};
      localparam int unsigned YHI[10] = '{0, 58, 91, 121, 150, 177, 204, 231, 257, 282};
      p = new;
      p.srandom(11376);
      foreach (cx[q]) begin
        cx[q] = 0;
        cy[q] = 0;
      end
      for (int i = 0; i < 1000; i++) begin
        randomize_result = p.randomize();
        `checkd(randomize_result, 1);
        `checkd(p.x >= BASE && p.x <= BASE + 9 && p.y >= BASE && p.y <= BASE + 9 && p.x < p.y, 1);
        cx[int'(p.x - BASE)]++;
        cy[int'(p.y - BASE)]++;
      end
      for (int q = 0; q < 10; q++) begin
        `check_within(cx[q], XLO[q], XHI[q]);
        `check_within(cy[q], YLO[q], YHI[q]);
      end
      // Without the bounds, x takes values past them
      p.bound_c.constraint_mode(0);
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.x < p.y, 1);
      `checkd(p.x >= BASE && p.x <= BASE + 9, 0);
    end

    // Bounded to 65536 values each, too many pairs to list: about three quarters of the pairs
    // have x in the lower half
    begin
      SpanPair p;
      int randomize_result;
      int low;
      p = new;
      low = 0;
      for (int i = 0; i < 60; i++) begin
        randomize_result = p.randomize();
        `checkd(randomize_result, 1);
        `checkd(p.x >= BASE && p.y < BASE + 65536 && p.x < p.y, 1);
        low += int'(p.x - BASE < 32768);
      end
      `check_within(low, 30, 59);
    end

    // Held below 2^256, too many values to list: about as many bits of x are set as clear
    begin
      TiedPair p;
      int randomize_result;
      int extreme;
      p = new;
      extreme = 0;
      for (int i = 0; i < 100; i++) begin
        randomize_result = p.randomize();
        `checkd(randomize_result, 1);
        `checkd(p.x < (513'd1 << 256) && p.y == p.x, 1);
        extreme += int'($countones(p.x) < 88 || $countones(p.x) > 168);
      end
      `checkd(extreme, 0);
    end

    // With a soft constraint kept: y takes its value, and x each value below it
    begin
      SoftPair p;
      int randomize_result;
      int unsigned cx[9];
      p = new;
      foreach (cx[q]) cx[q] = 0;
      for (int i = 0; i < 150; i++) begin
        randomize_result = p.randomize();
        `checkd(randomize_result, 1);
        `checkd(p.y == BASE + 9 && p.x >= BASE && p.x < p.y, 1);
        cx[int'(p.x - BASE)]++;
      end
      for (int q = 0; q < 9; q++) `checkd(cx[q] > 0, 1);
    end

    // Bounds of the variable of a member object of a derived class, which constrains it too
    begin
      Nested n;
      SubDerived d;
      int randomize_result;
      int unsigned cy[10];
      n = new;
      d = new;
      n.s = d;
      foreach (cy[q]) cy[q] = 0;
      for (int i = 0; i < 100; i++) begin
        randomize_result = n.randomize();
        `checkd(randomize_result, 1);
        `checkd(n.s.x >= BASE && n.y <= BASE + 9 && n.s.x < n.y && n.s.x != BASE + 5, 1);
        cy[int'(n.y - BASE)]++;
      end
      for (int q = 5; q < 10; q++) `checkd(cy[q] > 0, 1);
    end

    // Bounds of such a member read from state, moved between calls
    begin
      StateNested n;
      StateSubDerived d;
      int randomize_result;
      n = new;
      d = new;
      n.s = d;
      d.lo = TOP - 1000;
      repeat (5) begin
        randomize_result = n.randomize();
        `checkd(randomize_result, 1);
        `checkd(d.x >= TOP - 1000 && d.x <= TOP - 997 && d.x != TOP - 999 && d.x < n.y, 1);
      end
      d.lo = TOP - 2;
      repeat (5) begin
        randomize_result = n.randomize();
        `checkd(randomize_result, 1);
        `checkd(d.x >= TOP - 2 && d.x <= TOP + 1 && d.x != TOP - 1 && d.x < n.y, 1);
      end
    end

    // Bounded to negative values: each value of the pair is drawn
    begin
      SignedPair s;
      int randomize_result;
      int unsigned ca[10];
      s = new;
      foreach (ca[q]) ca[q] = 0;
      for (int i = 0; i < 100; i++) begin
        randomize_result = s.randomize();
        `checkd(randomize_result, 1);
        `checkd(s.a >= -20 && s.b <= -11 && s.a < s.b, 1);
        ca[int'(s.a + 20)]++;
      end
      for (int q = 0; q < 9; q++) `checkd(ca[q] > 0, 1);
    end

    // Bounds under a guard that does not hold, or soft, give way to a hard constraint
    begin
      Loose l;
      int randomize_result;
      l = new;
      l.en = 0;
      randomize_result = l.randomize() with {x == BASE + 100;};
      `checkd(randomize_result, 1);
      `checkd(l.x == BASE + 100, 1);
      l.en = 1;
      randomize_result = l.randomize() with {x == BASE + 100;};
      `checkd(randomize_result, 0);
    end

    // Bounds read from state, of several values, of one, and of none
    begin
      StateBound b;
      int randomize_result;
      b = new;
      b.lo = BASE;
      b.hi = BASE + 3;
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.x >= BASE && b.x <= BASE + 3 && b.y == b.x + 1, 1);
      `checkd(b.tag[0] != b.tag[1] && b.tag[0] != b.tag[2] && b.tag[1] != b.tag[2], 1);
      b.lo = BASE + 2;
      b.hi = BASE + 2;
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.x == BASE + 2 && b.y == BASE + 3, 1);
      b.hi = BASE + 1;
      randomize_result = b.randomize();
      `checkd(randomize_result, 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
