// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A VPI library loaded at runtime (t_flag_main_vpi_dpi_lib_create.cpp) calls the DPI export of
// a library made by --protect-lib (IEEE 1800-2023 35.5.3)
`ifndef USE_LIB
module plib (
    input clk
);
  int ticks = 0;
  always @(posedge clk) ticks <= ticks + 1;
  export "DPI-C" function px;
  function int px();
    return 7;
  endfunction
endmodule
`endif

module t;
  reg clk = 0;
  always #5 clk = ~clk;
  plib p (.clk(clk));
  initial #100 $finish;
endmodule
