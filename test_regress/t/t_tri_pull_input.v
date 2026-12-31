// DESCRIPTION: Verilator: Top-level pulled inputs
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module top (
    input tri1 B,
    input tri0 C,
    output U,
    output V
);

  // Top-level pulled inputs have the values written
  assign U = B;
  assign V = C;

endmodule
