// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class H #(
    type T = int
);
  typedef H#(T) self_t;
  T v;
endclass

// A struct holding a handle to a class specialized by the struct
typedef struct c_t;
typedef H#(c_t)::self_t hh_t;
typedef struct {
  hh_t h;
  int k;
} c_t;

module t;
  c_t x;
endmodule
