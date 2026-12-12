// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef int q_t[$];

  // A method writing a cast converting its operand, in a constant expression
  localparam int P = q_t'(32'd7).pop_front();

  initial $display("%0d", P);
endmodule
