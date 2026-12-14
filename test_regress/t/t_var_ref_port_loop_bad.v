// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf (
    ref int r
);
endmodule

module t;
  // Ref ports connected only to each other
  leaf a (b.r);
  leaf b (a.r);
endmodule
