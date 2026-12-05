// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A VPI library loaded at runtime (t_flag_main_vpi_dpi_lib_create.cpp) calls a DPI export of a
// model with parameterized hierarchical blocks, outside of them

module plib (
    input clk
);
  export "DPI-C" function px;
  function int px();
    return 7;
  endfunction
endmodule

module hb #(
    parameter int W = 8
) (
    input clk,
    output logic [W-1:0] q
);
  /*verilator hier_block*/
  always @(posedge clk) q <= q + 1;
endmodule

module t;
  reg clk = 0;
  always #5 clk = ~clk;
  plib p (.clk(clk));
  logic [7:0] q8;
  logic [15:0] q16;
  hb #(.W(8)) u8 (
      .clk(clk),
      .q(q8)
  );
  hb #(.W(16)) u16 (
      .clk(clk),
      .q(q16)
  );
  initial #100 $finish;
endmodule
