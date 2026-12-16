// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With --bbox-unsup, an unknown method in the 'with' expression of a find method does not
// hide that the expression is not a Boolean value (IEEE 1800-2023 7.12.1)

module t;
  initial begin
    int q[$];
    int r[$];
    int n;
    string sd[];
    string sq[$];
    r = q.find() with (n.nosuch());
    r = q.find_index() with (sd.nosuch());
    r = q.find_last() with (sq.nosuch());
  end
endmodule
