// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Illegal unique groups (IEEE 1800-2023 18.5.4): a randc member, or members
// whose leaf elements aren't of equivalent types.

class RandcGrid;
  randc bit [4:0] grid[3][3];
  constraint c1 {foreach (grid[i, j]) grid[i][j] inside {[1 : 9]};}
  constraint c2 {foreach (grid[i]) unique {grid[i]};}
endclass

class RandcOneLeaf;
  randc bit [4:0] grid[3][1];
  constraint c1 {foreach (grid[i]) unique {grid[i]};}
endclass

class Inner;
  randc bit [4:0] val;
endclass

class RandcMemberScalar;
  rand Inner obj = new;
  constraint c1 {unique {obj.val};}
endclass

class RandcBareScalar;
  randc bit [4:0] x;
  constraint c1 {unique {x};}
endclass

class RandcGroups;
  randc bit [4:0] rc;
  rand bit [4:0] x;
  randc bit [4:0] rca[3];
  constraint c1 {unique {rc, x};}
  constraint c2 {unique {rca};}
endclass

class ArraySliceFirst;
  rand bit [4:0] grid[3][3];
  rand bit [3:0] arr[4];
  constraint c1 {foreach (grid[i, j]) grid[i][j] inside {[1 : 9]};}
  constraint c2 {unique {grid[0], arr};}
endclass

class ArraySliceSecond;
  rand bit [4:0] grid[3][3];
  rand bit [3:0] arr[4];
  constraint c1 {foreach (grid[i, j]) grid[i][j] inside {[1 : 9]};}
  constraint c2 {unique {arr, grid[0]};}
endclass

module t;
  initial begin
    automatic RandcGrid rg = new;
    automatic RandcOneLeaf rol = new;
    automatic RandcMemberScalar rms = new;
    automatic RandcBareScalar rbs = new;
    automatic RandcGroups rcg = new;
    automatic ArraySliceFirst asf = new;
    automatic ArraySliceSecond ass = new;
    void'(rg.randomize());
    void'(rol.randomize());
    void'(rms.randomize());
    void'(rbs.randomize());
    void'(rcg.randomize());
    void'(asf.randomize());
    void'(ass.randomize());
  end
endmodule
