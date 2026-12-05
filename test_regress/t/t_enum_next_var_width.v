// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef enum logic [2:0] {
    A = 3'd1,
    B = 3'd2,
    C = 3'd3
  } e_t;
  localparam byte unsigned U = 200;
  e_t e = A;
  // A constant step narrower than the argument warns once, as any argument would
  initial e = e.next(U + U);
endmodule
