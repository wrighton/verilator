// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int n = 3;
  const int c = 2;
  initial begin
    int q[$:n];
    int r[$:c + 1];
    q.push_back(1);
    r.push_back(1);
  end
endmodule
