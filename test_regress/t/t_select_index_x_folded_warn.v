// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input [15:0] v,
    output a
);
  // An index that folds to a constant with X's
  assign a = v[4'd7/4'd0];
endmodule
