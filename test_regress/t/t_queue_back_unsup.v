// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int q[$];

  // Only one '$' added in a queue index is relative to the back
  initial begin
    q[$+$] = 1;  // <--- Unsupported
    q = q[0:$+$];  // <--- Unsupported
  end
endmodule
