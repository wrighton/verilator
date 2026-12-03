// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of an object held by the objects of an array of class handles on the
// reductions of its own fixed-size arrays, sum, product, and, or and xor, with and without
// 'with', hold where a constraint of the object randomized reads the arrays' elements through
// the array's objects (IEEE 1800-2023 18.5.9), through one or two member objects, as one of a
// row of a two-dimensional array does; switched off by constraint_mode(0) one does not, and
// switched on again it does

class Fld;
  rand bit [7:0] w[3];
  rand bit [7:0] p[2];
  rand bit [3:0] q[3];
  rand bit [7:0] m[2][3];
  constraint c_sum {w.sum() with (int'(item)) < 100;}
  constraint c_and {w.and() with (int'(item[0])) == 1;}
  constraint c_product {p.product() with (int'(item)) == 6;}
  constraint c_xor {p.xor() == 8'h01;}
  constraint c_or {q.or() == 4'h7;}
  constraint c_sum_q {q.sum() < 4'h8;}
  constraint c_row {m[1].sum() with (int'(item)) == 30;}
endclass

class Deep;
  rand Fld g;
  function new();
    g = new;
  endfunction
endclass

class Elem;
  rand Fld f;
  rand Deep d;
  function new();
    f = new;
    d = new;
  endfunction
endclass

class Holder;
  rand Elem r[2];
  constraint c {
    foreach (r[i]) {
      r[i].f.w[0] != 8'd7;
      r[i].f.p[0] != 8'd7;
      r[i].f.q[0] != 4'd7;
      r[i].f.m[1][0] != 8'd7;
      r[i].d.g.w[1] != 8'd7;
      r[i].d.g.p[1] != 8'd7;
      r[i].d.g.q[1] != 4'd7;
      r[i].d.g.m[1][1] != 8'd7;
    }
  }
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

module t;
  // Constraints of f not met, but c_sum's if skipSum
  function automatic int bad(Fld f, bit skipSum);
    int n = 0;
    int sum = 0;
    foreach (f.w[k]) begin
      sum += int'(f.w[k]);
      n += f.w[k][0] ? 0 : 1;
    end
    if (!skipSum && sum >= 100) ++n;
    if (int'(f.p[0]) * int'(f.p[1]) != 6 || (f.p[0] ^ f.p[1]) != 8'h01) ++n;
    if ((f.q[0] | f.q[1] | f.q[2]) != 4'h7 || 4'(f.q[0] + f.q[1] + f.q[2]) >= 4'h8) ++n;
    if (int'(f.m[1][0]) + int'(f.m[1][1]) + int'(f.m[1][2]) != 30) ++n;
    return n;
  endfunction

  initial begin
    Holder h;
    int res;
    int freed;
    int sum;
    h = new;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      foreach (h.r[i]) begin
        `checkd(bad(h.r[i].f, 0), 0);
        `checkd(bad(h.r[i].d.g, 0), 0);
      end
    end
    // Switched off in one object, its array is free of it, and those of the others not
    h.r[0].f.c_sum.constraint_mode(0);
    freed = 0;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      `checkd(bad(h.r[0].f, 1), 0);
      `checkd(bad(h.r[1].f, 0), 0);
      `checkd(bad(h.r[0].d.g, 0), 0);
      sum = 0;
      foreach (h.r[0].f.w[k]) sum += int'(h.r[0].f.w[k]);
      if (sum >= 100) ++freed;
    end
    `checkd(freed > 0, 1'b1);
    h.r[0].f.c_sum.constraint_mode(1);
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      foreach (h.r[i]) begin
        `checkd(bad(h.r[i].f, 0), 0);
        `checkd(bad(h.r[i].d.g, 0), 0);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
