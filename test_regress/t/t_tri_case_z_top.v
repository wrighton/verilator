// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Ports of the top module as items of a case statement on a tristate expression (IEEE 1800-2023
// 12.5). Whether or not a caller drives the input, the expression, which is the input where
// enabled, matches it there; the output, which this module drives, never matches 'z.

module t (
    input logic [6:0] ti,
    output logic [6:0] to
);
  logic en = 0;
  wire [6:0] na;
  assign na = en ? ti : 'z;
  assign to = 7'h2a;
  initial begin
    int r;
    #1;
    r = 0;
    case (na)
      to: r = 1;
      default: r = 2;
    endcase
    `checkd(r, 2);
    en = 1;
    #1;
    r = 0;
    case (na)
      ti: r = 1;
      default: r = 2;
    endcase
    `checkd(r, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
