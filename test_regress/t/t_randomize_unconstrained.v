// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_le(gotv,maxv) do if ((gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp<=%0d\n", `__FILE__,`__LINE__, (gotv), (maxv)); `stop; end while(0);
// verilog_format: on

// A randomize() with no constraint in force gives each variable a value its type allows, each
// as likely: an enum's values, else all of its bits (IEEE 1800-2023 18.5.9)
typedef enum bit [2:0] {
  RED = 1,
  GREEN = 2,
  BLUE = 4,
  GOLD = 5
} color_e;

// Of 12 and 32 bits
typedef enum bit [11:0] {
  NEAR = 3,
  FAR = 12'hff0
} reach_e;
typedef enum int {
  COLD = -100000,
  WARM = 77
} heat_e;

class Base;
  rand color_e sel[16];
  rand bit [5:0] x;
  rand bit [3:0] u[4];
  rand bit [69:0] w;
  rand reach_e reach[2];
  rand heat_e heat;
  rand bit [5:0] dyn[];
  rand bit [5:0] que[$];
  rand bit [5:0] assoc[int];
  function new;
    dyn = new[3];
    que = '{1, 2, 3};
    assoc[-1] = 0;
    assoc[9] = 0;
  endfunction
endclass

// Constrains the variables of Base; Free, extending Base too, has none of these constraints
// (IEEE 1800-2023 18.5.2), randomized through a Base handle as well
class Sibling extends Base;
  constraint c_all {
    foreach (sel[i]) sel[i] == RED;
    x == 0;
  }
endclass

class Free extends Base;
endclass

// Of each kind of constraint, one alone in force
class Kinds extends Base;
  constraint c_hard {x < 10;}
  constraint c_soft {soft x == 3;}
  constraint c_unique {unique {u};}
  constraint c_dist {
    x dist {
      7 := 1,
      9 := 1
    };
  }
  constraint c_order {solve x before sel;}
  // Off, so that the randomizer draws the variables it names
  constraint c_names {
    w == 0;
    foreach (reach[i]) reach[i] == NEAR;
    heat == WARM;
    foreach (dyn[i]) dyn[i] == 0;
    foreach (que[i]) que[i] == 0;
    foreach (assoc[i]) assoc[i] == 0;
  }
endclass

class WithRandc extends Base;
  randc bit [2:0] r;
  constraint c_r {r != 7;}
endclass

// An enum wider than 32 bits
typedef enum bit [39:0] {
  NARROW = 0,
  WIDE = 40'h80_0000_0001
} wide_e;

class WithWide extends Base;
  rand wide_e we;
  constraint c_we {we == WIDE;}
endclass

class WithSize extends Base;
  rand int q[];
  constraint c_size {q.size() inside {[1 : 3]};}
endclass

module t;
  localparam int N = 200;

  // Each color as often over the calls, each value of the other enums occurs
  task automatic check_free(Base b, bit frozen, bit named);
    int counts[color_e];
    automatic int high = 0;
    int reached[reach_e];
    int heated[heat_e];
    automatic int moved = 0;
    automatic real chi = 0;
    for (int n = 0; n < N; ++n) begin
      if (b.randomize() != 1) `stop;
      foreach (b.sel[i]) begin
        if (!(b.sel[i] inside {RED, GREEN, BLUE, GOLD})) `stop;
        ++counts[b.sel[i]];
      end
      if (frozen) `checkd(b.x, 37);
      high += int'(b.w[69:64] != 0);
      foreach (b.reach[i]) begin
        if (!(b.reach[i] inside {NEAR, FAR})) `stop;
        ++reached[b.reach[i]];
      end
      if (!(b.heat inside {COLD, WARM})) `stop;
      ++heated[b.heat];
      // The elements of arrays of any kind are drawn, their sizes and keys kept
      `checkd(b.dyn.size(), 3);
      `checkd(b.que.size(), 3);
      `checkd(b.assoc.num(), 2);
      if (!b.assoc.exists(-1) || !b.assoc.exists(9)) `stop;
      moved += int'(b.dyn[2] != 0 && b.que[0] != 1 && b.assoc[9] != 0);
    end
    foreach (counts[c]) begin
      automatic real e = real'(N) * 16 / 4;
      chi += (counts[c] - e) * (counts[c] - e) / e;
    end
    `checkd(counts.num(), 4);
    if (named && (moved == 0 || reached.num() != 2 || heated.num() != 2)) `stop;
    // Of a fixed seed, 3 degrees of freedom, p = 1e-6 at 30.66
    if (chi > 30.66) begin
      $write("%%Error: color counts %p, chi-square %0.2f\n", counts, chi);
      `stop;
    end
    // The bits above 64 of a wide variable are drawn too
    if (named && high == 0) `stop;
  endtask

  initial begin
    automatic Sibling s = new;
    automatic Free f = new;
    automatic Kinds k = new;
    automatic WithRandc rc = new;
    automatic WithSize sz = new;
    automatic WithWide ww = new;
    automatic Base b;
    automatic string mode = "free";
    void'($value$plusargs("mode=%s", mode));
    k.constraint_mode(0);
    case (mode)
      "sibling": begin
        if (s.randomize() != 1) `stop;
        `checkd(s.sel[3], RED);
        `checkd(s.x, 0);
      end
      "free": begin
        b = f;
        check_free(b, 0, 0);
      end
      "off": check_free(k, 0, 1);
      "frozen": begin
        k.x = 37;
        k.x.rand_mode(0);
        check_free(k, 1, 1);
      end
      "elemmode": begin
        // An element of rand_mode off keeps its value
        k.u[2] = 7;
        k.u[2].rand_mode(0);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          `checkd(k.u[2], 7);
        end
      end
      "hard": begin
        k.c_hard.constraint_mode(1);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          `check_le(k.x, 9);
        end
      end
      "soft": begin
        k.c_soft.constraint_mode(1);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          `checkd(k.x, 3);
        end
      end
      "unique": begin
        k.c_unique.constraint_mode(1);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          foreach (k.u[i]) foreach (k.u[j]) if (i != j && k.u[i] == k.u[j]) `stop;
        end
      end
      "dist": begin
        k.c_dist.constraint_mode(1);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          if (!(k.x inside {7, 9})) `stop;
        end
      end
      "order": begin
        k.c_order.constraint_mode(1);
        repeat (20) begin
          if (k.randomize() != 1) `stop;
          foreach (k.sel[i]) if (!(k.sel[i] inside {RED, GREEN, BLUE, GOLD})) `stop;
        end
      end
      "with": begin
        repeat (20) begin
          if (k.randomize() with {x < 10;} != 1) `stop;
          `check_le(k.x, 9);
        end
      end
      "randc": begin
        automatic bit [7:0] seen = 0;
        rc.c_r.constraint_mode(0);
        repeat (8) begin
          if (rc.randomize() != 1) `stop;
          seen[rc.r] = 1;
        end
        // A cycle takes each value once
        `checkd(seen, 8'hff);
      end
      "wide": begin
        ww.c_we.constraint_mode(0);
        repeat (20) begin
          if (ww.randomize() != 1) `stop;
          if (!(ww.we inside {NARROW, WIDE})) `stop;
        end
      end
      "size": begin
        repeat (20) begin
          if (sz.randomize() != 1) `stop;
          if (!(sz.q.size() inside {[1 : 3]})) `stop;
        end
      end
      default: `stop;
    endcase
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
