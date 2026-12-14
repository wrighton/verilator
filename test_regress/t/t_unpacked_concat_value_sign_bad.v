// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {int a;} s_t;
  typedef union {int a;} u_t;
  s_t s;
  u_t u;
  int q[$];
  int d[];
  byte q8[$];
  int i;
  initial begin
    // An unpacked struct or union value is not an int element
    q = {q, s};
    d = {u, u};
    // A value item is truncated to the element as assigned, with a warning
    q8 = {q8, i};
  end
endmodule
