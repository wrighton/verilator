// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  byte q[$];
  int iq[$];
  bit [7:0] fa[2];
  string s;

  initial begin
    // Braces cast to a string take no array, but a queue or dynamic array of bytes beside a
    // string
    s = string'({q, q});
    s = string'({2{q}});
    s = string'({q, {4'h4, 4'h3}});
    s = string'({iq, s});
    s = string'({fa, s});
    s = string'({{2{q}}, "B"});
    $stop;
  end

endmodule
