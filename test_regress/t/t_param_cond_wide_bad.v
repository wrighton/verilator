// DESCRIPTION: Verilator: Verilog Test module
//
// A conditional operator with an unsigned operand is unsigned (IEEE 1800-2023 11.8.1), so a range
// bound of one with a negative parameter is a huge number, not that parameter
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  localparam longint W = -6;
  localparam U = 33'd3;
  logic [(1'b1 ? W : U):3] v;
endmodule
