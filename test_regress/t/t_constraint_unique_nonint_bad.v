// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Illegal unique groups (IEEE 1800-2023 18.5.4): a member whose leaf elements aren't integral
// or real.

typedef struct {rand bit [2:0] f;} unpacked_elem_s;
class UnpackedStructRows;
  rand unpacked_elem_s grid[2][3];
  constraint c {foreach (grid[i]) unique {grid[i]};}
endclass

class HandleElem;
  rand bit [2:0] f;
endclass
class HandleRows;
  rand HandleElem grid[2][3];
  constraint c {foreach (grid[i]) unique {grid[i]};}
endclass

class StringRows;
  rand bit unused;
  string grid[2][3];
  constraint c {foreach (grid[i]) unique {grid[i]};}
endclass

class StringPair;
  rand bit unused;
  string s1;
  string s2;
  constraint c {unique {s1, s2};}
endclass

module t;
  initial begin
    automatic UnpackedStructRows usr = new;
    automatic HandleRows hr = new;
    automatic StringRows sr = new;
    automatic StringPair sp = new;
    void'(usr.randomize());
    void'(hr.randomize());
    void'(sr.randomize());
    void'(sp.randomize());
  end
endmodule
