// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An override of a hierarchical block's parameter of a data type is extended to that type
// first (IEEE 1800-2023 10.8)
// verilator lint_off WIDTHEXPAND
module leaf #(
    parameter logic [14:0] P = '0
) (
    output logic [14:0] o
);
  /*verilator hier_block*/
  assign o = P;
endmodule
// verilator lint_on WIDTHEXPAND

module t;
  localparam bit [6:0] L = 0;
  logic [14:0] o;
  leaf #(.P(~L)) u_leaf (.o(o));

  initial begin
    #1;
    `checkh(o, 15'h7fff);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
