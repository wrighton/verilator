// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  typedef struct {rand int f; rand bit [7:0] g;} st_t;
  rand int n;
  rand int m[2][2];
  rand st_t s[2][2];
  constraint c1 {solve n before m[1][0];}
  constraint c2 {solve s[0][1].f before n;}
endclass
module t;
  Cls c;
  initial begin
    c = new;
    void'(c.randomize());
    $finish;
  end
endmodule
