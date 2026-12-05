// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  typedef enum logic [7:0] {
    E0 = 8'd3,
    E1 = 8'd17,
    E2 = 8'd200
  } e_t;

  function automatic e_t nx(e_t v, int unsigned k);
    return v.next(k);
  endfunction

  localparam e_t P = nx(E1, 2);

  initial $display("%0d", P);

endmodule
