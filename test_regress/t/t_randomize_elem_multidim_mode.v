// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The two-dimensional arrays of the object of an element of an array of class handles whose
// rand_mode() is switched off, and those of an object it holds, keep their values where a
// constraint of the object randomized reads their elements (IEEE 1800-2023 18.8), while those
// of the other elements are solved; switched on again, they are solved again

class Leaf;
  rand bit [7:0] a[2][2];
endclass

class Item;
  rand bit [7:0] g[2][3];
  rand Leaf f;
  function new();
    f = new;
  endfunction
endclass

class Holder;
  rand Item r[3];
  constraint c {
    foreach (r[i]) {
      foreach (r[i].g[j, k]) r[i].g[j][k] > 8'd10;
      foreach (r[i].f.a[j, k]) r[i].f.a[j][k] > 8'd10;
    }
  }
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

module t;
  initial begin
    Holder h;
    int res;
    int moved;
    h = new;
    foreach (h.r[i]) begin
      foreach (h.r[i].g[j, k]) h.r[i].g[j][k] = 8'd40;
      foreach (h.r[i].f.a[j, k]) h.r[i].f.a[j][k] = 8'd50;
    end
    h.r[1].rand_mode(0);
    moved = 0;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      foreach (h.r[1].g[j, k]) `checkd(h.r[1].g[j][k], 8'd40);
      foreach (h.r[1].f.a[j, k]) `checkd(h.r[1].f.a[j][k], 8'd50);
      foreach (h.r[i]) begin
        foreach (h.r[i].g[j, k]) `checkd(h.r[i].g[j][k] > 8'd10, 1'b1);
        foreach (h.r[i].f.a[j, k]) `checkd(h.r[i].f.a[j][k] > 8'd10, 1'b1);
      end
      if (h.r[0].g[1][2] != 8'd40 && h.r[2].f.a[1][1] != 8'd50) ++moved;
    end
    `checkd(moved > 5, 1'b1);
    // Switched on again, solved again
    h.r[1].rand_mode(1);
    moved = 0;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      foreach (h.r[1].g[j, k]) `checkd(h.r[1].g[j][k] > 8'd10, 1'b1);
      foreach (h.r[1].f.a[j, k]) `checkd(h.r[1].f.a[j][k] > 8'd10, 1'b1);
      if (h.r[1].g[0][0] != 8'd40 && h.r[1].f.a[0][1] != 8'd50) ++moved;
    end
    `checkd(moved > 5, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
