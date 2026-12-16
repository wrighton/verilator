// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  class Cls;
  endclass
  typedef struct {int a;} us_t;

  Cls c;
  chandle h;
  us_t us;
  typedef int fa_t[2];
  int iq[$];
  int fa[2];
  fa_t tf;
  int da[];
  int aa[int];
  bit sel;
  longint x;

  initial begin
    // Not integral, so not vector concatenation operands
    x = {iq, 32'd1};
    x = {fa, fa};
    x = {fa};
    x = {2{fa}};
    x = sel ? {iq, iq} : 64'd7;
    x = {c, 1'b1};
    x = {h};
    x = {us, 32'd1};
    x = {da, 32'd1};
    x = {32'd1, aa};
    x = {tf};
  end

endmodule
