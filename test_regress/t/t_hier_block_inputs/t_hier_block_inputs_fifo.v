// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module tbi_fifo #(
    parameter type T = logic
) (
    input T i,
    output T o
);
  assign o = i;
endmodule
