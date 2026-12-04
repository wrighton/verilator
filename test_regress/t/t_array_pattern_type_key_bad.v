// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  // An element no index, type or default key covers is an error (IEEE 1800-2023 10.9.1)
  int partial[3] = '{0: 1, byte: 2};
  byte unmatched[2] = '{1: 3, int: 4};
endmodule
