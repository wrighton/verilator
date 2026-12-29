// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Lint-clean with -Wwarn-UNUSEDSIGNAL
class Bounds;
  typedef struct {
    bit [7:0] lo;
    bit [7:0] hi;
  } range_t;
  bit [7:0] lo = 3;
  bit [7:0] hi = 9;
  bit [7:0] fixed[2];
  bit [7:0] que[$];
  range_t pair;
  rand bit [7:0] by_member;
  rand bit [7:0] by_fixed;
  rand bit [7:0] by_que;
  rand bit [7:0] by_pair;
  rand bit [7:0] by_two;
  constraint c_member {by_member dist {[lo : hi] := 1};}
  constraint c_fixed {by_fixed dist {[fixed[0] : fixed[1]] := 1};}
  constraint c_que {by_que dist {[que[0] : que[1]] := 1};}
  constraint c_pair {by_pair dist {[pair.lo : pair.hi] := 1};}
  constraint c_two {by_two dist {lo := 1, [fixed[0] : fixed[1]] := 2};}
  function new();
    fixed = '{3, 9};
    que = '{3, 9};
    pair.lo = 3;
    pair.hi = 9;
  endfunction
endclass

module t;
  initial begin
    automatic Bounds b = new;
    if (b.randomize() != 1) $stop;
    if (!(b.by_member inside {[3 : 9]}) || !(b.by_two inside {[3 : 9]})) $stop;
    if (!(b.by_fixed inside {[3 : 9]}) || !(b.by_que inside {[3 : 9]})) $stop;
    if (!(b.by_pair inside {[3 : 9]})) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
