// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int v = 3;
  function int lim();
    return v;
  endfunction
  initial begin
    int q[$:lim()];
    q.push_back(1);
  end
endmodule
