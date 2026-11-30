// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Naming 'C#(9)' creates that specialization, whose own 'T' differs from 'C#(5)::T'
class C #(
    int W = 5
);
  typedef enum {
    A,
    B
  } T;
  typedef C#(9) O;
  T x;
  C#(5)::T y;
  C#()::T z;
  function void copy();
    x = y;  // Bad in 'C#(9)': the enum type of another specialization
    x = z;  // Bad in 'C#(9)': the enum type of the default specialization
  endfunction
endclass

// A typedef of its own default specialization does not make that one its own
class E #(
    int K = 12
);
  typedef enum {
    EA,
    EB
  } T;
  typedef E#() D;
  T x;
  function void set(E#()::T k);
    x = k;  // Bad in 'E#(25)': the enum type of the default specialization
  endfunction
endclass

// Named only in a declaration, another specialization's enum type is not its own
class F #(
    int W = 5
);
  typedef enum logic [W-1:0] {
    FA = 1,
    FB = 2
  } T;
  T x;
  F#(5)::T y;
  function void copy();
    x = y;  // Bad in 'F#(9)': the enum type of another specialization
  endfunction
endclass

module t;
  C #(5) c = new;
  E #(25) e = new;
  F #(9) f = new;
endmodule
