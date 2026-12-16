// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A streaming concatenation nested in another one, whose operand is of an
// unsupported type
module t;
  class C;
    bit [6:0] x;
  endclass

  initial begin
    C h;
    string sa[2];
    bit [6:0] a;
    bit [14:0] r;
    h = new;
    r = {<<5{a, {>>{h}}}};
    r = {>>{{<<{sa}}, a}};
  end
endmodule
