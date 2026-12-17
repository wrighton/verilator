// DESCRIPTION: Verilator: A write through the VPI into a model restored from a checkpoint, under
// -fvpi-write-invalidation, runs the readers of the variable written
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    output int y
);
  int x  /*verilator public_flat_rw*/ = 0;
  assign y = x + 10;
endmodule
