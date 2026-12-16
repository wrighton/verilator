// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A class handle among the operands of a streaming concatenation streams the
// members of its object, or nothing when null (IEEE 1800-2023 11.4.14.1)
module t;
  class C;
    bit [6:0] x;
  endclass

  typedef C c_t;
  typedef bit [14:0] r_t;

  initial begin
    C h;
    C n;
    c_t t;
    bit [6:0] a;
    bit [14:0] r;
    bit [20:0] w;
    h = new;
    r = {>>{a, h}};
    r = {<<{h, a}};
    w = {>>{a, n, a}};
    w = {>>{a, {<<{a, h}}}};
    r = {>>{h, n}};
    w = {>>{t, a}};
    r = r_t'({>>{a, h}});
    r = 15'({>>{a, h}});
    {>>{a, h}} = r;
  end
endmodule
