// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A block whose register the VPI writes calls a function of the user, which throws out of the
// evaluation
module t (
    input logic clk,
    input logic [7:0] in,
    input logic [7:0] other,  // Changes, but not an input of the blocks
    output logic [7:0] out,
    output logic [7:0] out_import
);
  real r;
  real r_import;
  sub u (
      .clk,
      .in(in & {8{other != 8'hff}}),
      .out,
      .r
  );
  sub_import u_import (
      .clk,
      .in(in & {8{other != 8'hff}}),
      .out(out_import),
      .r(r_import)
  );
endmodule

module sub (
    input logic clk,
    input logic [7:0] in,
    output logic [7:0] out,
    output real r
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/ = 8'd0;
  assign out = in ^ cfg;
  always @(posedge clk) if (cfg != 8'd0) $stop;
  assign r = 0.0;
endmodule

// The forceable signal beside the call of the imported function keeps the guard off
module sub_import (
    input logic clk,
    input logic [7:0] in,
    output logic [7:0] out,
    output real r
);
  /*verilator hier_block*/
  import "DPI-C" function void dpii_report();
  logic [7:0] cfg  /*verilator public_flat_rw*/  /*verilator forceable*/ = 8'd0;
  assign out = in ^ cfg;
  always @(cfg) if (cfg != 8'd0) dpii_report();
  assign r = 0.0;
endmodule
