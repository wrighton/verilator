// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int a[int];
  int r;
  initial begin
    r = a[32'bx];
    a[32'bz] = 1;
    r = a.exists(32'bx);
    a.delete(32'bz);
  end
endmodule
