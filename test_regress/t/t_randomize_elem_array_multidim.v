// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fixed-size array members of more than one dimension of the objects of a rand handle array
// that the containing object solves are solved with them, by the objects' constraints and the
// containing object's, and a unique constraint of the containing object may name an array of
// an object, of one or more dimensions, or a row of it (IEEE 1800-2023 18.5.4)

typedef bit [3:0] quad_t[4];

class Elem;
  rand bit [3:0] row[4];
  rand bit [3:0] grid[2][4];
  rand quad_t tgrid[2];
  constraint c_grid {foreach (grid[i, j]) grid[i][j] != 4'd15;}
  constraint c_tgrid {foreach (tgrid[i, j]) tgrid[i][j] < 4'd12;}
endclass

// Bounds that are not zero based, descending and ascending, and leaves wider than 32 and 64 bits
class Bounded;
  rand bit [32:0] off[1:3][2:0];
  rand bit signed [64:0] asc[0:1][3:2];
  constraint c_off {foreach (off[i, j]) off[i][j] < 33'h1_0000_0010;}
endclass

class BoundedHolder;
  rand Bounded objs[2];
  constraint c {
    objs[1].off[3][0] == 33'h1_0000_0005;
    objs[1].off[1][2] == 33'h1_0000_0007;
    objs[0].asc[1][2] == -65'sd3;
    objs[0].asc[0][3] == 65'sh1_0000_0000_0000_0001;
    foreach (objs[k]) objs[k].asc[1][3] > 65'sd10;
  }
  function new();
    foreach (objs[k]) objs[k] = new;
  endfunction
endclass

class Holder;
  rand Elem objs[2];
  constraint c {
    objs[0].grid[1][2] == 4'd6;
    foreach (objs[k]) objs[k].grid[0][0] < 4'd2;
    unique {objs[1].grid[1]};
  }
  function new();
    foreach (objs[k]) objs[k] = new;
  endfunction
endclass

class WholeHolder;
  rand Elem objs[2];
  rand bit gate;
  constraint c {
    unique {objs[0].row};
    unique {objs[1].grid};
    objs[1].tgrid[0][3] == 4'd9;
    if (gate) {unique {objs[0].tgrid[1]};}
  }
  function new();
    foreach (objs[k]) objs[k] = new;
  endfunction
endclass

// The arrays of the objects of a handle array that is not rand are state
class HandleRow;
  rand bit [2:0] row[4];
  rand bit [2:0] grid[2][4];
endclass
class HandleArrayRows;
  rand HandleRow objs[2];
  HandleRow sobjs[2];
  constraint c1 {unique {objs[0].row};}
  constraint c2 {unique {sobjs[1].row};}
  constraint c3 {unique {objs[1].row[1:2]};}
  constraint c4 {unique {objs[0].grid[1]};}
  function new();
    foreach (objs[k]) objs[k] = new;
    foreach (sobjs[k]) sobjs[k] = new;
  endfunction
endclass

module t;
  function automatic bit distinct4(bit [3:0] a[4]);
    for (int i = 0; i < 4; ++i)
      for (int j = i + 1; j < 4; ++j) if (a[i] == a[j]) return 0;
    return 1;
  endfunction

  initial begin
    automatic Holder h = new;
    automatic WholeHolder w = new;
    automatic HandleArrayRows har = new;
    automatic BoundedHolder bh = new;
    bit [32:0] offFrozen[1:3][2:0];
    bit [3:0] seen[$];
    bit [3:0] frozen[2][4];
    int ok;

    repeat (20) begin
      ok = h.randomize();
      `checkd(ok, 1)
      `checkd(h.objs[0].grid[1][2], 4'd6)
      foreach (h.objs[k]) begin
        `checkd(h.objs[k].grid[0][0] < 4'd2, 1'b1)
        foreach (h.objs[k].grid[i, j]) `checkd(h.objs[k].grid[i][j] != 4'd15, 1'b1)
      end
      `checkd(distinct4(h.objs[1].grid[1]), 1'b1)

      ok = w.randomize();
      `checkd(ok, 1)
      `checkd(distinct4(w.objs[0].row), 1'b1)
      seen = {};
      foreach (w.objs[1].grid[i, j]) seen.push_back(w.objs[1].grid[i][j]);
      `checkd(seen.unique().size(), 8)
      `checkd(w.objs[1].tgrid[0][3], 4'd9)
      foreach (w.objs[k]) begin
        foreach (w.objs[k].tgrid[i, j]) `checkd(w.objs[k].tgrid[i][j] < 4'd12, 1'b1)
      end
      if (w.gate) `checkd(distinct4(w.objs[0].tgrid[1]), 1'b1)

      ok = w.randomize() with {
        gate == 1'b1;
        unique {objs[1].row};
      };
      `checkd(ok, 1)
      `checkd(distinct4(w.objs[0].tgrid[1]), 1'b1)
      `checkd(distinct4(w.objs[1].row), 1'b1)
    end

    // An array whose rand_mode is off in an object keeps its values, which the solve reads
    foreach (frozen[i, j]) frozen[i][j] = 4'(i * 4 + j);
    frozen[0][0] = 4'd1;
    frozen[1][2] = 4'd6;
    h.objs[0].grid = frozen;
    h.objs[0].grid.rand_mode(0);
    repeat (5) begin
      ok = h.randomize();
      `checkd(ok, 1)
      `checkd(h.objs[0].grid == frozen, 1'b1)
    end
    frozen[1][2] = 4'd5;
    h.objs[0].grid = frozen;
    ok = h.randomize();
    `checkd(ok, 0)
    `checkd(h.objs[0].grid == frozen, 1'b1)
    h.objs[0].grid.rand_mode(1);

    repeat (10) begin
      ok = bh.randomize();
      `checkd(ok, 1)
      `checkd(bh.objs[1].off[3][0], 33'h1_0000_0005)
      `checkd(bh.objs[1].off[1][2], 33'h1_0000_0007)
      `checkd(bh.objs[0].asc[1][2], -65'sd3)
      `checkd(bh.objs[0].asc[0][3], 65'sh1_0000_0000_0000_0001)
      foreach (bh.objs[k]) begin
        `checkd(bh.objs[k].asc[1][3] > 65'sd10, 1'b1)
        foreach (bh.objs[k].off[i, j]) `checkd(bh.objs[k].off[i][j] < 33'h1_0000_0010, 1'b1)
      end
    end
    // Frozen, each element keeps its value at its own position in each dimension
    foreach (offFrozen[i, j]) offFrozen[i][j] = 33'h1_0000_0000 + 33'(i * 3 + j);
    offFrozen[3][0] = 33'h1_0000_0005;
    offFrozen[1][2] = 33'h1_0000_0007;
    bh.objs[1].off = offFrozen;
    bh.objs[1].off.rand_mode(0);
    repeat (5) begin
      ok = bh.randomize();
      `checkd(ok, 1)
      `checkd(bh.objs[1].off == offFrozen, 1'b1)
    end
    bh.objs[1].off.rand_mode(1);

    // The state row of sobjs[1] is all zero, so not unique
    ok = har.randomize();
    `checkd(ok, 0)
    har.sobjs[1].row = '{3'd0, 3'd1, 3'd2, 3'd3};
    repeat (20) begin
      ok = har.randomize();
      `checkd(ok, 1)
      `checkd(har.sobjs[1].row == '{3'd0, 3'd1, 3'd2, 3'd3}, 1'b1)
      for (int i = 0; i < 4; ++i)
        for (int j = i + 1; j < 4; ++j) begin
          `checkd(har.objs[0].row[i] == har.objs[0].row[j], 1'b0)
          `checkd(har.objs[0].grid[1][i] == har.objs[0].grid[1][j], 1'b0)
        end
      `checkd(har.objs[1].row[1] == har.objs[1].row[2], 1'b0)
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
