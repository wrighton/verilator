// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A driver of unequal strengths of an unpacked array net, which strength resolution does not
// support, as with equal strengths: it reports errors, not an internal error

module t (
    input logic [2:0] d[1:0],
    inout wire [2:0] q[1:0]
);
  assign (strong0, weak1) q = d;
endmodule
