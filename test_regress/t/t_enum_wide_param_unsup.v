// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  typedef enum logic [95:0] {
    E01 = 96'h1,
    ELARGE = 96'h1234_4567_abcd_1234_4567
  } my_t;

  localparam my_t P0 = E01;
  localparam my_t P1 = P0.next();

  initial $display("%x", P1);

endmodule
