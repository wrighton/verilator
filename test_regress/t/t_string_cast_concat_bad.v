// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  int iq[$];
  string s;

  initial begin
    // Braces cast to a string take only queues or dynamic arrays of bytes among arrays
    s = string'({iq, iq});
    $stop;
  end

endmodule
