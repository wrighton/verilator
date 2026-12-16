// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A constant unpacked array concatenation whose rows are reversed into place is not constant
module t #(
    parameter int PQ[$][0:1] = '{'{1, 2}, '{3, 4}}
);
  localparam int LQ[$][1:0] = {PQ};
  int a;
  initial a = LQ[0][1];
endmodule
