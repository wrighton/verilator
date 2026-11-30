// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {
    int a;
    int b;
  } s_t;

  int q[$];
  s_t s;
  s_t sa[2];

  initial begin
    s = {>>{q}};
    sa = {<<8{q}};
    force s = {>>{q}};
    // verilator lint_off IEEEMAYDEPRECATE
    assign s = {>>{q}};
    // verilator lint_on IEEEMAYDEPRECATE
  end
endmodule
