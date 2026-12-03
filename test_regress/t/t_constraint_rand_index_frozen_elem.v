// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Elements of a rand array of two dimensions read through random indices, while the array is
// state: with its rand_mode off, or left out of the arguments of randomize() (IEEE 1800-2023
// 18.8, 18.11), they read the array's current elements at the solved indices
class Cube;
  rand bit [7:0] x;
  rand bit [7:0] y;
  rand bit [7:0] z;
  rand bit [7:0] t[3][4];
  rand bit [1:0] i;
  rand bit [1:0] j;
  constraint c {
    i < 3;
    x == t[i][j];  // Both indices random
    y == t[2][j];  // An inner constant index
    z == t[i][1];  // An outer constant index
  }
  function new();
    foreach (t[a, b]) t[a][b] = 8'(a * 16 + b);
  endfunction
  function bit holds();
    return x == t[i][j] && y == t[2][j] && z == t[i][1];
  endfunction
endclass

// Outer dimensions of a dynamic array and a queue, and inner indices that may be past the last
// element, which reads zero (IEEE 1800-2023 7.4.5)
class Rows;
  rand bit [7:0] x;
  rand bit [7:0] y;
  rand bit [7:0] z;
  rand bit [7:0] d[][3];
  rand bit [7:0] q[$][2];
  rand bit [7:0] f[3][3];
  rand int i;
  rand int j;
  constraint c {
    i inside {[0 : 1]};
    j inside {[0 : 3]};
    x == d[i][j];
    y == q[i][j];
    z == f[i][j];
  }
  function new();
    d = new[2];
    foreach (d[a, b]) d[a][b] = 8'(a * 16 + b + 1);
    q = '{'{8'h71, 8'h72}, '{8'h81, 8'h82}};
    foreach (f[a, b]) f[a][b] = 8'(a * 16 + b + 9);
  endfunction
  function bit holds();
    return x == (j < 3 ? d[i][j] : 8'h0) && y == (j < 2 ? q[i][j] : 8'h0)
        && z == (j < 3 ? f[i][j] : 8'h0);
  endfunction
endclass

module t;
  initial begin
    automatic Cube o = new;
    automatic Rows r = new;
    int ok;
    int bad;

    o.t.rand_mode(0);
    bad = 0;
    repeat (20) begin
      ok = o.randomize();
      `checkd(ok, 1);
      if (!o.holds()) ++bad;
    end
    `checkd(bad, 0);
    // Each pair of indices, each element read at its value
    for (int a = 0; a < 3; ++a) begin
      for (int b = 0; b < 4; ++b) begin
        ok = o.randomize() with {
          i == 2'(a);
          j == 2'(b);
        };
        `checkd(ok, 1);
        `checkd(o.x, 8'(a * 16 + b));
        `checkd(o.y, 8'(32 + b));
        `checkd(o.z, 8'(a * 16 + 1));
      end
    end
    foreach (o.t[a, b]) `checkd(o.t[a][b], 8'(a * 16 + b));

    // The arguments of randomize() leave the array out
    o.t.rand_mode(1);
    bad = 0;
    repeat (20) begin
      ok = o.randomize(x, y, z, i, j);
      `checkd(ok, 1);
      if (!o.holds()) ++bad;
    end
    `checkd(bad, 0);
    foreach (o.t[a, b]) `checkd(o.t[a][b], 8'(a * 16 + b));

    // With its rand_mode on the array is solved too
    bad = 0;
    repeat (20) begin
      ok = o.randomize();
      `checkd(ok, 1);
      if (!o.holds()) ++bad;
    end
    `checkd(bad, 0);

    r.d.rand_mode(0);
    r.q.rand_mode(0);
    r.f.rand_mode(0);
    bad = 0;
    repeat (20) begin
      ok = r.randomize();
      `checkd(ok, 1);
      if (!r.holds()) ++bad;
    end
    `checkd(bad, 0);
    // Each pair of indices, also past the last element of a row
    for (int a = 0; a < 2; ++a) begin
      for (int b = 0; b < 4; ++b) begin
        ok = r.randomize() with {
          i == a;
          j == b;
        };
        `checkd(ok, 1);
        `checkd(r.x, b < 3 ? 8'(a * 16 + b + 1) : 8'h0);
        `checkd(r.y, b < 2 ? (a == 0 ? 8'h71 + 8'(b) : 8'h81 + 8'(b)) : 8'h0);
        `checkd(r.z, b < 3 ? 8'(a * 16 + b + 9) : 8'h0);
      end
    end
    `checkd(r.d[1][2], 8'h13);
    `checkd(r.q[1][1], 8'h82);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
