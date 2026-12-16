// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 11.4.14.3: an output port is the source of a stream target connected to it
module sub (
    output bit [3:0] o[$][$]
);
  initial o.push_back('{4'h1, 4'h2});
endmodule

module t;
  bit [3:0] a;
  bit [3:0] b;
  sub i_sub (.o({>>{a, b}}));
endmodule
