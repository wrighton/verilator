// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A multi-dimensional rand array is declared element by element up to 65536 elements
class AtLimit;
  rand bit a[1][65536];
  constraint c {a[0][3] == 1;}
endclass

class OverLimit;
  rand bit b[1][65537];
  constraint c {b[0][3] == 1;}
endclass

module t;
  initial begin
    automatic AtLimit a = new;
    automatic OverLimit b = new;
    if (a.randomize() != 1 || a.a[0][3] != 1) $stop;
    if (b.randomize() != 1 || b.b[0][3] != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
