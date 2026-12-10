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
  // Select of 33 to 64 bits of a variable whose force reads the variable itself
  logic [69:5] sig = 65'({3{32'h1eae000e}});
  logic [46:0] high;
  initial begin
    #1;
    force sig = sig | (65'h1 << 64);
    #1;
    high = sig[69:23];
    `checkh(high, 47'h47ab800387ab);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
