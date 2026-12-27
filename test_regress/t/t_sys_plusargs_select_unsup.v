// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic [15:0] x;
  logic [71:0] queue[$];
  int change;
  initial begin
    @($value$plusargs("HEX=%h", x[7:0]) or change);
    @($value$plusargs("HEX=%h", queue[1]) or change);
  end
endmodule
