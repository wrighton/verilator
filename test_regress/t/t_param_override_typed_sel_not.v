// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off WIDTHEXPAND

// The select of a one-bit parameter, an operand of '~' in the override of a parameter of an
// explicit type, is extended to the type before it is inverted (IEEE 1800-2023 10.8, 11.6.1)

module sub #(
    parameter logic [7:0] P = 8'h00
) (
    output logic [7:0] o
);
  assign o = P;
endmodule

module t;
  localparam logic [0:0] L = 1'b1;
  logic [7:0] o;
  sub #(.P(~L[0])) u (.o(o));

  initial begin
    #1;
    `checkh(o, 8'hfe);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
