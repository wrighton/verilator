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
// elements of its own fixed-size arrays, of one or two dimensions, and those of the array's
// objects on them, hold where a constraint of the object randomized reads those elements
// through the array's objects (IEEE 1800-2023 18.5.9), through one or two member objects, with
// its scalar fields read too; switched off by constraint_mode(0) they do not, and switched on
// again they do

class Fld;
  rand bit [63:0] w[2];
  rand bit [7:0] m[2][3];
  rand bit [7:0] s;
  constraint c_w {foreach (w[k]) w[k] < 64'd1000;}
  constraint c_m {foreach (m[a, b]) m[a][b] < 8'd100;}
  constraint c_s {s < 8'd50;}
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
  constraint c_own {f.w[1] < 64'd500;}
  function new();
    f = new;
    d = new;
  endfunction
endclass

class Holder;
  rand Elem r[2];
  constraint c {
    foreach (r[i]) {
      r[i].f.w[0] != 64'd7;
      r[i].f.m[1][2] != 8'd7;
      r[i].f.s != 8'd7;
      r[i].d.g.w[1] != 64'd7;
    }
  }
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

module t;
  // Fields of the objects of h over their own constraints, but r[0].f.w's if skipW0
  function automatic int over(Holder h, bit skipW0);
    int n = 0;
    foreach (h.r[i]) begin
      if (!(skipW0 && i == 0)) foreach (h.r[i].f.w[k]) n += h.r[i].f.w[k] >= 1000 ? 1 : 0;
      foreach (h.r[i].f.m[a, b]) n += h.r[i].f.m[a][b] >= 100 ? 1 : 0;
      n += h.r[i].f.s >= 50 ? 1 : 0;
      foreach (h.r[i].d.g.w[k]) n += h.r[i].d.g.w[k] >= 1000 ? 1 : 0;
      n += h.r[i].f.w[1] >= 500 ? 1 : 0;
    end
    return n;
  endfunction

  initial begin
    Holder h;
    int res;
    int freed;
    h = new;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      `checkd(over(h, 0), 0);
      foreach (h.r[i]) begin
        `checkd(h.r[i].f.w[0] != 64'd7 && h.r[i].f.m[1][2] != 8'd7, 1'b1);
        `checkd(h.r[i].f.s != 8'd7 && h.r[i].d.g.w[1] != 64'd7, 1'b1);
      end
    end
    // Switched off in one object, its elements are free of it, and those of the others not
    h.r[0].f.c_w.constraint_mode(0);
    freed = 0;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      `checkd(over(h, 1), 0);
      if (h.r[0].f.w[0] >= 1000) ++freed;
    end
    `checkd(freed > 5, 1'b1);
    h.r[0].f.c_w.constraint_mode(1);
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      `checkd(over(h, 0), 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
