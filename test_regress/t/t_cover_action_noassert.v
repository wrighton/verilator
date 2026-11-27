// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under --no-assert, covers with pass statements leave the model as it is without them

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  int n = 0;
  function void count();
    n++;
  endfunction

`ifndef NO_COVERS
  cover sequence (@(posedge clk) cyc[0] ##[1:512] cyc[1]) n++;
  always @(posedge clk) cover #0 (cyc[2]) count();
`endif
endmodule
