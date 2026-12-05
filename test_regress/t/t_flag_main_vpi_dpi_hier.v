// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A VPI library loaded at runtime (t_flag_main_vpi_dpi_hier.cpp) calls the DPI exports of a
// hierarchical block and of the top (IEEE 1800-2023 35.5.3)
module sub (
    input clk
);
  /*verilator hier_block*/
  int ticks = 0;
  always @(posedge clk) ticks <= ticks + 1;
  export "DPI-C" function hx;
  function int hx();
    return 5;
  endfunction
endmodule

module t;
  reg clk = 0;
  always #5 clk = ~clk;
  sub u (.clk(clk));
  export "DPI-C" function tx;
  function int tx();
    return 9;
  endfunction
  initial #100 $finish;
endmodule
