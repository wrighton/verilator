// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Elem;
  rand bit [7:0] x;
endclass

typedef struct {
  rand Elem items[4];
  rand bit [7:0] y;
} s_t;

class S;
  rand s_t s;
  rand bit [1:0] r;
  constraint c {
    s.items[2].x > 200;
    s.items[r].x < 10;
    s.y == 5;
  }
  function new;
    foreach (s.items[i]) s.items[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic S o = new;
    void'(o.randomize());
  end
endmodule
