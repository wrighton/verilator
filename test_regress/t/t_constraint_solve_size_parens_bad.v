// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  rand int n;
  rand int d[4];
  constraint c1 {solve d.max before n;}
  constraint c2 {solve n before d.max;}
endclass

module t;
  Cls c;
  initial begin
    c = new;
    void'(c.randomize());
    $finish;
  end
endmodule
