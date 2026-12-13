// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class W #(
    type T = int
);
  typedef T t;
endclass

// A struct containing itself through a class parameter value
typedef struct c_t;
typedef W#(c_t)::t w_t;
typedef struct {w_t c;} c_t;

module t;
  c_t x;
endmodule
