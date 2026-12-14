// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkq1(gotq,expv) do if (gotq.size() !== 1 || gotq[0] !== (expv)) begin $write("%%Error: %s:%0d:  got size=%0d [0]='h%x exp='h%x\n", `__FILE__,`__LINE__, gotq.size(), gotq[0], (expv)); `stop; end while(0);
// verilog_format: on

// min and max of a wildcard associative array are a Verilator extension (IEEE 1800-2023 7.8.1)
module t;
  initial begin
    int wc[*];
    int wcv[$];
    wc[1] = -9;
    wc[2] = 9;
    wc[3] = -1;
    wc[4] = 32'sh7fff_ffff;
    wc[5] = 32'sh8000_0000;
    wcv = wc.min;
    `checkq1(wcv, 32'sh8000_0000);
    wcv = wc.max;
    `checkq1(wcv, 32'sh7fff_ffff);
    wc.delete(4);
    wc.delete(5);
    wcv = wc.min;
    `checkq1(wcv, -9);
    wcv = wc.max;
    `checkq1(wcv, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
