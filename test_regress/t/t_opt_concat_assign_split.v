// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assignments of variables to concatenations, each split once into its parts
module t;
  logic [14:0] in;
  logic o0, o1, o2, o3, o4, o5, o6, o7, o8, o9, o10, o11, o12, o13, o14;
  assign {o14, o13, o12, o11, o10, o9, o8, o7, o6, o5, o4, o3, o2, o1, o0} = in;

  logic [15:0] w;
  logic [2:0] p0;
  logic [8:0] p1;
  logic [3:0] p2;
  assign {p2, p1, p0} = w;

  initial begin
    in = 15'h5a3c;
    w = 16'hc3a5;
    #1;
    `checkh({o14, o13, o12, o11, o10, o9, o8, o7, o6, o5, o4, o3, o2, o1, o0}, 15'h5a3c);
    `checkh(p0, 3'h5);
    `checkh(p1, 9'h074);
    `checkh(p2, 4'hc);
    in = 15'h21e7;
    w = 16'h3c5a;
    #1;
    `checkh({o14, o13, o12, o11, o10, o9, o8, o7, o6, o5, o4, o3, o2, o1, o0}, 15'h21e7);
    `checkh({p2, p1, p0}, 16'h3c5a);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
