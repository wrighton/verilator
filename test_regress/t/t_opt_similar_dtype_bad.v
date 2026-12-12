// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A structure of two members of one type is not the type of one whose members are a similar
// type and a different one, though the first members match, in either direction

class Leaf #(
    int P = 0
);
  typedef struct {bit [7 + (P % 2):0] v;} s_t;
endclass

typedef struct {bit [7:0] w;} other_t;

class Pair #(
    type A = int,
    type B = int
);
  typedef struct {
    A a;
    B b;
  } s_t;
endclass

typedef Pair#(Leaf#(0)::s_t, Leaf#(0)::s_t)::s_t same_t;
typedef Pair#(Leaf#(2)::s_t, other_t)::s_t mixed_t;

module t;
  task automatic take(ref same_t x);
  endtask

  task automatic take_mixed(ref mixed_t y);
  endtask

  mixed_t m;
  same_t s;
  initial begin
    take(m);
    take_mixed(s);
  end
endmodule
