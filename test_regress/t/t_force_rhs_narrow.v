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
  // Test: nets forced in part and whole from variables of each storage width, packed next to
  // each other
  logic [0:0] r1 = 1'b1;
  logic [2:0] r3 = 3'b101;
  logic [6:0] r7 = 7'h55;
  logic [8:0] r9 = 9'h1a5;
  logic [16:0] r17 = 17'h1a5a5;
  logic [32:0] r33 = 33'h1a5a5a5a5;
  logic [2:0] k = 3'b000;
  wire [0:0] n1 = k[0];
  wire [2:0] n3 = k;
  wire [6:0] n7 = {4'b0, k};
  wire [8:0] n9 = {6'b0, k};
  wire [16:0] n17 = {14'b0, k};
  wire [32:0] n33 = {30'b0, k};
  wire [6:0] p7 = {4'b0, k};
  wire [32:0] p33 = {30'b0, k};
  initial begin
    force n1 = r1;
    force n3 = r3;
    force n7 = r7;
    force n9 = r9;
    force n17 = r17;
    force n33 = r33;
    force p7[5:1] = r7[4:0];
    force p33[31:3] = r33[28:0];
    #1;
    `checkh(n1, 1'b1);
    `checkh(n3, 3'b101);
    `checkh(n7, 7'h55);
    `checkh(n9, 9'h1a5);
    `checkh(n17, 17'h1a5a5);
    `checkh(n33, 33'h1a5a5a5a5);
    `checkh(p7, {1'b0, 5'h15, 1'b0});
    `checkh(p33, {1'b0, 29'h05a5a5a5, 3'b000});
    k = 3'b111;
    r7 = 7'h2a;
    r33 = 33'h05a5a5a5a;
    #1;
    `checkh(n7, 7'h2a);
    `checkh(p7, {1'b0, 5'h0a, 1'b1});
    `checkh(p33, {1'b0, 29'h1a5a5a5a, 3'b111});
    release n7;
    release p33;
    #1;
    `checkh(n7, 7'h07);
    `checkh(p33, 33'h7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
