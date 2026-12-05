// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A VPI library loaded at runtime (t_flag_main_vpi_dpi.cpp) reads 'count', and calls the DPI
// export 'dpix_add' in the scope of this module (IEEE 1800-2023 35.5.3)
module t;

  reg clk  /*verilator public_flat_rw*/;
  reg [31:0] count  /*verilator public_flat_rw*/;

  export "DPI-C" function dpix_add;
  function int dpix_add(input int a);
    return a + count;
  endfunction

  initial begin
    clk = 0;
    count = 0;
  end

  always #5 clk = ~clk;

  always @(posedge clk) count <= count + 1;

  // Fail rather than hang if the VPI library never finishes the simulation
  initial #100000 $stop;

endmodule
