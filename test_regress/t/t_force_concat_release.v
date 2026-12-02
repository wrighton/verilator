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
  // A force of a concatenation of variables and of nets, its value changing while forced, and its
  // parts released one by one
  logic [3:0] a = 0;
  logic [3:0] b = 0;
  logic [7:0] c = 0;
  logic [3:0] da = 4'h7;
  logic [3:0] db = 4'h8;
  wire [3:0] wa = da;
  wire [3:0] wb = db;
  logic [15:0] v = 16'h1234;
  logic [7:0] w = 8'h5a;
  initial begin
    #1;
    force {a, b, c} = v;
    force {wa, wb} = w;
    #1;
    `checkh({a, b, c}, 16'h1234);
    `checkh({wa, wb}, 8'h5a);
    v = 16'habcd;
    w = 8'hc3;
    #1;
    `checkh({a, b, c}, 16'habcd);
    `checkh({wa, wb}, 8'hc3);
    // A released variable keeps its value until written; a released net takes its driver's
    release b;
    release wb;
    #1;
    `checkh(b, 4'hb);
    `checkh(wb, 4'h8);
    b = 4'h5;
    v = 16'h0f0f;
    w = 8'h96;
    #1;
    `checkh({a, b, c}, 16'h050f);
    `checkh({wa, wb}, 8'h98);
    release a;
    release c;
    release wa;
    #1;
    `checkh(wa, 4'h7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
