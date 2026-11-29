// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The members of the objects of a multi-dimensional array of rand handles that the containing
// object's constraints read, arrays included, are solved with the objects, as the members'
// rand_mode allows; a failed call leaves every object as it was. No other class here randomizes
// the objects' class.

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] w;
  rand bit [7:0] sc;
  rand bit [7:0] vals[3];
endclass

class Grid;
  rand Elem m[2][3:1];
  constraint c_one {m[1][1].vals[0] == 8'd2;}
  constraint c_all {foreach (m[i, j]) m[i][j].vals[1] == 8'(i * 4 + j);}
  constraint c_sum {m[0][2].vals.sum() with (int'(item)) == 30;}
  constraint c_sc {foreach (m[i, j]) m[i][j].sc < 8'd10;}
  constraint c_cross {
    m[1][3].vals[2] == m[1][3].v;
    m[1][3].w == m[1][3].v;
  }
  function new();
    foreach (m[i, j]) m[i][j] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Grid g = new;
    int randomize_result;
    int changes;
    bit [7:0] last;
    bit [7:0] kept_sc;
    bit [7:0] kept_vals[3];

    repeat (16) begin
      randomize_result = g.randomize();
      `checkd(randomize_result, 1);
      `checkd(g.m[1][1].vals[0], 2);
      foreach (g.m[i, j]) `checkd(g.m[i][j].vals[1], 8'(i * 4 + j));
      `checkd(g.m[0][2].vals.sum() with (int'(item)), 30);
      foreach (g.m[i, j]) `checkd(g.m[i][j].sc < 10, 1);
      `checkd(g.m[1][3].vals[2], g.m[1][3].v);
      `checkd(g.m[1][3].w, g.m[1][3].v);
      if (g.m[1][3].v != last) ++changes;
      last = g.m[1][3].v;
    end
    `checkd(changes > 2, 1);
    // An array, or a value member, whose rand_mode is off in its object keeps its values, which
    // the solve reads; contradicted, the call fails and keeps all
    g.m[1][3].vals.rand_mode(0);
    g.m[1][3].vals[2] = 8'd77;
    randomize_result = g.randomize();
    `checkd(randomize_result, 1);
    `checkd(g.m[1][3].vals[2], 77);
    `checkd(g.m[1][3].v, 77);
    `checkd(g.m[1][3].w, 77);
    g.m[1][3].vals.rand_mode(1);
    g.m[1][3].v.rand_mode(0);
    g.m[1][3].v = 8'd55;
    randomize_result = g.randomize();
    `checkd(randomize_result, 1);
    `checkd(g.m[1][3].v, 55);
    `checkd(g.m[1][3].vals[2], 55);
    `checkd(g.m[1][3].w, 55);
    g.m[1][3].vals.rand_mode(0);
    g.m[1][3].vals[2] = 8'd56;
    kept_sc = g.m[0][1].sc;
    kept_vals = g.m[0][1].vals;
    randomize_result = g.randomize();
    `checkd(randomize_result, 0);
    `checkd(g.m[1][3].v, 55);
    `checkd(g.m[1][3].vals[2], 56);
    `checkd(g.m[0][1].sc, kept_sc);
    `checkd(g.m[0][1].vals == kept_vals, 1);
    g.m[1][3].vals.rand_mode(1);
    g.m[1][3].v.rand_mode(1);
    randomize_result = g.randomize();
    `checkd(randomize_result, 1);
    // A frozen value member that a constraint of all the objects contradicts: the other objects
    // keep their values
    g.m[1][1].sc.rand_mode(0);
    g.m[1][1].sc = 8'd50;
    kept_sc = g.m[0][1].sc;
    kept_vals = g.m[0][1].vals;
    randomize_result = g.randomize();
    `checkd(randomize_result, 0);
    `checkd(g.m[1][1].sc, 50);
    `checkd(g.m[0][1].sc, kept_sc);
    `checkd(g.m[0][1].vals == kept_vals, 1);
    g.m[1][1].sc.rand_mode(1);
    randomize_result = g.randomize();
    `checkd(randomize_result, 1);
    // A null object, whose members the constraints read, fails the call
    g.m[1][2] = null;
    randomize_result = g.randomize();
    `checkd(randomize_result, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
