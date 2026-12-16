// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A concatenation or assignment whose rows are reversed into place is not yet evaluated as a
// constant
module t #(
    parameter int PR[$][0:1] = '{'{1, 2}, '{3, 4}}
);
  localparam int LR[$][1:0] = {PR};
  localparam int LA[$][1:0] = PR;
  int a;
  initial a = LR[0][1] + LA[0][1];
endmodule
