// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic [7:0] at_limit[4];
  logic [7:0] over_limit[5];
  logic [7:0] src4[4];
  logic [7:0] src5[5];

  initial begin
    force at_limit = src4;
    release at_limit;
    force over_limit = src5;  // Bad
    release over_limit;  // Bad
  end
endmodule
