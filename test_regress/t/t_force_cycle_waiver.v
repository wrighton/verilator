// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t (
    input bit ga,
    input bit gb,
    input logic [1:0] sa,
    input logic [2:0] sb,
    // The forces below form a cycle through 'av' and 'bv', which is waived on 'av' only
    /* verilator lint_off UNOPTFLAT */
    output logic [0:0] av,
    /* verilator lint_on UNOPTFLAT */
    output logic [1:0] bv,
    output wire [1:0] whole_a,
    output wire [2:0] whole_b
);
  wire [1:0] a = 2'd1;
  wire [2:0] b = 3'd5;
  assign whole_a = a;
  assign whole_b = b;
  always_comb av = 1'(a);
  always_comb bv = 2'(b);

  // The inputs are not driven, so hold any value
  initial begin
    #1;
    `checkh(av, 1'b1);
    `checkh(bv, 2'd1);
    force a = 2'(bv) ^ sa;
    force b = 3'(av) ^ sb;
    force a = ga ? 2'(bv) : sa;
    force b = gb ? 3'(av) : sb;
    #1;
    `checkh(whole_a, ga ? 2'(bv) : sa);
    `checkh(whole_b, gb ? 3'(av) : sb);
    `checkh(av, 1'(whole_a));
    `checkh(bv, 2'(whole_b));
    release a;
    release b;
    #1;
    `checkh(whole_a, 2'd1);
    `checkh(whole_b, 3'd5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
