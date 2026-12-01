// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int t3[3];
  int q[$];
  int d[];
  int fa[2];
  int x;
  bit s;
  logic [7:0] c6;
  logic [7:0] c0;
  logic [15:0] g0[3];
  logic [15:0] lq[$];
  logic [15:0] ld[];

  initial begin
    // Braces in a conditional operand are a vector concatenation, which has no common type
    // with a queue or dynamic array beside it, for a fixed-size target, whatever the selector
    t3 = {s ? q : {x, x}, x};
    t3 = {s ? {x, x} : d, x};
    t3 = {1'b1 ? q : {x, x}, x};
    t3 = {1'b0 ? {x, x} : d, x};
    g0 = {c0, s ? lq : {c6, c0}};
    g0 = {c0, 1'b0 ? ld : {c6, c0}};
    // Nor with a fixed-size array
    t3 = {s ? fa : {x, x}, x};
  end
endmodule
