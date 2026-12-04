// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An array of random elements passed to a function of a constraint is solved before the call,
// and the call sees the solved elements (IEEE 1800-2023 18.5.11), also of the size the solve
// chooses for it

class Cls;
  rand bit en[];
  rand int unsigned m[];

  function int first_set(bit v[]);
    foreach (v[i]) begin
      if (v[i]) return i;
    end
    return -1;
  endfunction

  constraint c_en {
    en.size() == 6;
    en.sum() with (int'(item)) inside {[1 : 3]};
  }
  constraint c_m {
    m.size() == 3;
    foreach (m[i]) m[i] == first_set(en);
  }
endclass

class Sums;
  rand bit [3:0] fixed[4];
  rand bit [3:0] q[$];
  rand bit [1:0] grid[2][3];
  rand bit [3:0] y;
  rand int x_fixed;
  rand int x_q;
  rand int x_grid;

  function int sum_fixed(bit [3:0] a[4], bit [3:0] b);
    int s = int'(b);
    foreach (a[i]) s += int'(a[i]);
    return s;
  endfunction
  function int sum_q(bit [3:0] a[$]);
    int s = 0;
    foreach (a[i]) s += int'(a[i]);
    return s;
  endfunction
  function int sum_grid(bit [1:0] a[2][3]);
    int s = 0;
    foreach (a[i, j]) s += int'(a[i][j]);
    return s;
  endfunction

  constraint c {
    foreach (fixed[i]) fixed[i] < 4;
    y < 5;
    x_fixed == sum_fixed(fixed, y);
    q.size() inside {[1 : 5]};
    foreach (q[i]) q[i] < 3;
    x_q == sum_q(q);
    x_grid == sum_grid(grid);
  }
endclass

class Inner;
  rand bit [3:0] d[];
endclass

// An array reached through a member select, of a size the solve chooses
class Outer;
  rand Inner in;
  rand int x;

  function new();
    in = new;
  endfunction

  function int sum(bit [3:0] a[]);
    int r = 0;
    foreach (a[i]) r += int'(a[i]);
    return r;
  endfunction

  constraint c {
    in.d.size() inside {[1 : 6]};
    foreach (in.d[i]) in.d[i] < 8;
    x == sum(in.d);
  }
endclass

module t;
  initial begin
    automatic Cls obj = new;
    automatic Sums sums = new;
    automatic Outer outer = new;
    int ok;
    repeat (20) begin
      ok = obj.randomize();
      `checkd(ok, 1);
      `checkd(obj.en.size(), 6);
      foreach (obj.m[i]) `checkd(obj.m[i], obj.first_set(obj.en));
    end
    repeat (20) begin
      ok = sums.randomize();
      `checkd(ok, 1);
      `checkd(sums.x_fixed, sums.sum_fixed(sums.fixed, sums.y));
      `checkd(sums.x_q, sums.sum_q(sums.q));
      `checkd(sums.x_grid, sums.sum_grid(sums.grid));
    end
    repeat (20) begin
      ok = outer.randomize();
      `checkd(ok, 1);
      `checkd(outer.x, outer.sum(outer.in.d));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
