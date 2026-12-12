// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t;
  logic [1:0] a = 2'd0;
  logic [1:0] b = 2'd1;
  logic [1:0] r;
  // A continuous read of 'r' before the procedure reading it
  wire [1:0] cr = r;

  // Many reads of 'r' in a procedure, each seeing the blocking write to 'a' before it
  initial begin
    assign r = 2'b01;
    #1;
    assign r = b;
    #1;
    assign r = a;
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    a = 2'd3;
    `checkh(r, 2'd3);
    a = 2'd2;
    `checkh(r, 2'd2);
    a = 2'd1;
    `checkh(r, 2'd1);
    a = 2'd0;
    `checkh(r, 2'd0);
    #1;
    `checkh(cr, r);
    deassign r;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
