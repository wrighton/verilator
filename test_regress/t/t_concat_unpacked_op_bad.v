// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  int iq[$];
  int fa[2];
  bit sel;
  longint x;

  initial begin
    // Unpacked arrays are not integral, so not vector concatenation operands
    x = {iq, 32'd1};
    x = {fa, fa};
    x = {fa};
    x = {2{fa}};
    x = sel ? {iq, iq} : 64'd7;
  end

endmodule
