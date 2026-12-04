// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A row of a non-random array, selected by a random index, compared with a whole array: the
// constraint holds whenever it is enabled, before or after constraint_mode() turns it off, and
// an index out of range reads a row of zeros (IEEE 1800-2023 7.4.5), as an element does

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Row;
  rand bit [7:0] frame[2];
  bit [7:0] target[8][2];
  rand int idx;
  constraint c {frame == target[idx];}
  constraint c_range {idx inside {[0 : 7]};}
  function new();
    foreach (target[i]) target[i] = '{8'(i + 1), 8'(i * 16 + 2)};
  endfunction
endclass

// An index out of range reads zeros
class Free;
  rand bit [7:0] frame[2];
  bit [7:0] target[8][2];
  rand int idx;
  constraint c {frame == target[idx];}
  constraint c_range {idx inside {[-4 : 11]};}
  function new();
    foreach (target[i]) target[i] = '{8'(i + 1), 8'(i * 16 + 2)};
  endfunction
endclass

class Differ;
  rand bit [1:0] frame[2];
  bit [1:0] target[4][2];
  rand bit [1:0] idx;
  constraint c {frame != target[idx];}
  function new();
    foreach (target[i]) target[i] = '{2'(i), 2'(3 - i)};
  endfunction
endclass

// A row of rows, on the left, and a row of a descending range
class Deep;
  rand bit [7:0] f2[2][2];
  bit [7:0] t3[4][2][2];
  rand bit [1:0] i3;
  rand bit [7:0] fd[1:0];
  bit [7:0] td[4][1:0];
  rand bit [1:0] id;
  constraint c3 {t3[i3] == f2;}
  constraint cd {fd == td[id];}
  function new();
    foreach (t3[i, j, k]) t3[i][j][k] = 8'(i * 16 + j * 4 + k);
    foreach (td[i, j]) td[i][j] = 8'(i * 16 + j + 1);
  endfunction
endclass

module t;
  initial begin
    Row r;
    Free f;
    Differ d;
    Deep dp;
    int seen[int];
    int ok;
    bit [7:0] zero[2];
    int inside_;
    int outside;

    // Enabled: each row
    r = new;
    repeat (100) begin
      ok = r.randomize();
      `checkd(ok, 1);
      `checkd(r.frame == r.target[r.idx], 1'b1);
      seen[r.idx] = 1;
    end
    `checkd(seen.num(), 8);

    // Disabled before the first randomize(), and toggled
    r = new;
    r.c.constraint_mode(0);
    repeat (10) begin
      ok = r.randomize();
      `checkd(ok, 1);
    end
    r.c.constraint_mode(1);
    repeat (10) begin
      ok = r.randomize();
      `checkd(ok, 1);
      `checkd(r.frame == r.target[r.idx], 1'b1);
    end
    r.c.constraint_mode(0);
    r.frame = '{8'hff, 8'hff};
    ok = r.randomize() with {frame[0] == 8'hee;};
    `checkd(ok, 1);
    `checkd(r.frame[0], 8'hee);
    r.c.constraint_mode(1);
    ok = r.randomize();
    `checkd(ok, 1);
    `checkd(r.frame == r.target[r.idx], 1'b1);

    // Out of range, a row of zeros
    f = new;
    zero = '{8'h0, 8'h0};
    inside_ = 0;
    outside = 0;
    repeat (200) begin
      ok = f.randomize();
      `checkd(ok, 1);
      if (f.idx >= 0 && f.idx < 8) begin
        `checkd(f.frame == f.target[f.idx[2:0]], 1'b1);
        ++inside_;
      end else begin
        `checkd(f.frame == zero, 1'b1);
        ++outside;
      end
    end
    `checkd(inside_ > 0, 1'b1);
    `checkd(outside > 0, 1'b1);

    // Inequality: any element differs
    d = new;
    repeat (50) begin
      ok = d.randomize();
      `checkd(ok, 1);
      `checkd(d.frame != d.target[d.idx], 1'b1);
    end

    dp = new;
    repeat (50) begin
      ok = dp.randomize();
      `checkd(ok, 1);
      `checkd(dp.f2 == dp.t3[dp.i3], 1'b1);
      `checkd(dp.fd == dp.td[dp.id], 1'b1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
