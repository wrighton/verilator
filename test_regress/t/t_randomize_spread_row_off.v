// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

typedef enum bit [1:0] {
  LO,
  MID,
  HI
} level_e;

// Chains on a selector array that are no row chains (see t_randomize_spread_row): each is
// spread as before, and its constraints hold. Of more bits than UniGen2 samples.
class Shapes;
  // Of a selector of another declared range, read at another index
  rand bit [1:0] selShift[1:40];
  rand int shift[40];
  constraint c_shift {
    foreach (shift[i]) {
      if (selShift[i+1] == 0) shift[i] inside {[0 : 9]};
      else shift[i] inside {[100 : 109]};
    }
  }
  // Of a selector of the same declared range, read at the next index
  rand bit [1:0] selNext[40];
  rand int next[40];
  constraint c_next {
    foreach (next[i]) {
      if (selNext[i+1] == 0) next[i] inside {[0 : 9]};
      else next[i] inside {[100 : 109]};
    }
  }
  // Of a selector also read by another constraint, of its elements together
  rand bit [1:0] selPair[40];
  rand int pair[40];
  constraint c_pairSel {foreach (selPair[i]) if (i > 0) selPair[i] != selPair[i-1];}
  constraint c_pair {
    foreach (pair[i]) {
      if (selPair[i] == 0) pair[i] inside {[0 : 9]};
      else pair[i] inside {[100 : 109]};
    }
  }
  // Of a selector by the column of a two-dimensional array
  rand bit [1:0] selCol[8];
  rand int col[5][8];
  constraint c_col {
    foreach (col[i, j]) {
      if (selCol[j] == 0) col[i][j] inside {[0 : 9]};
      else col[i][j] inside {[100 : 109]};
    }
  }
  // Of an enum selector no dist draws
  rand level_e selEnum[40];
  rand int lvl[40];
  constraint c_lvl {
    foreach (lvl[i]) {
      if (selEnum[i] == LO) lvl[i] inside {[0 : 9]};
      else lvl[i] inside {[100 : 109]};
    }
  }
  // Of a condition reading the index
  rand bit [1:0] selIdx[40];
  rand int idx[40];
  constraint c_idx {
    foreach (idx[i]) {
      if (selIdx[i] == 0 && i < 20) idx[i] inside {[0 : 9]};
      else idx[i] inside {[100 : 109]};
    }
  }
  // Of a branch holding a conditional on the index
  rand bit [1:0] selIf[40];
  rand int inner[40];
  constraint c_inner {
    foreach (inner[i]) {
      if (selIf[i] == 0) {
        if (i < 20) inner[i] inside {[0 : 9]};
        else inner[i] inside {[0 : 4]};
      } else {
        inner[i] inside {[100 : 109]};
      }
    }
  }
  // Of a selector an inline constraint reads
  rand bit [1:0] selWith[40];
  rand int with_[40];
  constraint c_with {
    foreach (with_[i]) {
      if (selWith[i] == 0) with_[i] inside {[0 : 9]};
      else with_[i] inside {[100 : 109]};
    }
  }
  // Whether v is in the range of the branch taken, the low one if low
  static function bit inBranch(int v, bit low);
    return low ? v inside {[0 : 9]} : v inside {[100 : 109]};
  endfunction
  function void check();
    foreach (shift[i]) if (!inBranch(shift[i], selShift[i+1] == 0)) `stop;
    foreach (next[i]) if (!inBranch(next[i], i == 39 || selNext[i+1] == 0)) `stop;
    foreach (selPair[i]) if (i > 0 && selPair[i] == selPair[i-1]) `stop;
    foreach (pair[i]) if (!inBranch(pair[i], selPair[i] == 0)) `stop;
    foreach (col[i, j]) if (!inBranch(col[i][j], selCol[j] == 0)) `stop;
    foreach (lvl[i]) if (!inBranch(lvl[i], selEnum[i] == LO)) `stop;
    foreach (idx[i]) if (!inBranch(idx[i], selIdx[i] == 0 && i < 20)) `stop;
    foreach (inner[i]) begin
      if (!inBranch(inner[i], selIf[i] == 0) || (selIf[i] == 0 && i >= 20 && inner[i] > 4)) `stop;
    end
    foreach (with_[i]) if (!inBranch(with_[i], selWith[i] == 0)) `stop;
  endfunction
endclass

// Of a selector whose rand_mode is used
class Mode;
  rand bit [1:0] sel[40];
  rand int arr[40];
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] inside {[0 : 9]};
      else arr[i] inside {[100 : 109]};
    }
  }
endclass

module t;
  initial begin
    automatic Shapes o = new;
    automatic Mode m = new;
    for (int n = 0; n < 20; ++n) begin
      if (o.randomize() with {selWith[3] == 1;} != 1) `stop;
      o.check();
      if (o.selWith[3] != 1) `stop;
      m.sel[5].rand_mode(n % 2 != 0);
      if (m.randomize() != 1) `stop;
      foreach (m.arr[i]) if (!Shapes::inBranch(m.arr[i], m.sel[i] == 0)) `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
