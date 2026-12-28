// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Part-selects whose start folds to a constant past the end of the vector, once optimized, so are
// all zero for two-state vectors (IEEE 1800-2023 11.5.1)

module t (
    input clk
);
  localparam bit [96:1] TABLE = 96'h0123_4567_89ab_cdef_7654_3210;
  int cyc = 0;
  bit [96:1] vec;
  bit narrow;
  bit [30:0] product;
  bit [29:0] selected;
  bit [29:0] looked_up;
  bit [29:0] in_range;
  bit [29:0] expected;

  // The reduction is always zero, as is all of its operand but one bit
  always_ff @(posedge clk) begin
    product <= 31'(32'd1 * vec[(&(vec&96'(narrow)))?40 : 127+:30]);
    selected <= vec[7'(-(!(&(vec&96'(narrow)))))+:30];
    looked_up <= TABLE[(&(vec&96'(narrow)))?40 : 127+:30];
    in_range <= vec[(&(vec&96'(narrow)))?127 : 40+:30];
    expected <= vec[69:40];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    narrow <= ~narrow;
    vec <= {vec[95:1], ~vec[96] ^ vec[5]};
    `checkh(product, 31'h0);
    `checkh(selected, 30'h0);
    `checkh(looked_up, 30'h0);
    `checkh(in_range, expected);
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
