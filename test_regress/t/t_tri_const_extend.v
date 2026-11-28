// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unsigned constant with a Z top bit, extended to a wider net, drives Z only in its own bits
// (IEEE 1800-2023 11.8.2), so another driver of the net still drives the others
module t;
  logic en1;
  logic en2;
  logic [3:0] d1;
  logic [3:0] d2;
  wire [7:0] x;
  // verilator lint_off WIDTH
  assign x = en1 ? d1 : 4'bz;
  // verilator lint_on WIDTH
  assign x = en2 ? {4'h0, d2} : 8'bz;
  // A signed one extends its Z top bit
  logic signed [3:0] sd;
  wire signed [7:0] sx;
  // verilator lint_off WIDTH
  assign sx = en1 ? sd : 4'sbz;
  // verilator lint_on WIDTH
  assign sx = en2 ? 8'sh0a : 8'bz;

  initial begin
    sd = 4'sh5;
    d1 = 4'h5;
    d2 = 4'ha;
    en1 = 1'b0;
    en2 = 1'b1;
    #1;
    `checkh(x, 8'h0a);
    `checkh(sx, 8'sh0a);
    en1 = 1'b1;
    en2 = 1'b0;
    #1;
    `checkh(x, 8'h05);
    `checkh(sx, 8'sh05);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
