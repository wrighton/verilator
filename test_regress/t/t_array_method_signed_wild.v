// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkq1(gotq,expv) do if (gotq.size() !== 1 || gotq[0] !== (expv)) begin $write("%%Error: %s:%0d:  got size=%0d [0]='h%x exp='h%x\n", `__FILE__,`__LINE__, gotq.size(), gotq[0], (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// min and max of wildcard associative arrays, an extension (IEEE 1800-2023 7.8.1), order
// signed values by value
module t;
  initial begin
    int wc[*];
    int wcv[$];
    bit signed [69:0] ww[*];
    bit signed [69:0] wwv[$];
    wc[1] = -9;
    wc[2] = 9;
    wcv = wc.min;
    `checkq1(wcv, -9);
    wcv = wc.max;
    `checkq1(wcv, 9);
    // Test: elements wider than 64 bits
    ww[1] = -70'sd5;
    ww[2] = 70'sd5;
    ww[3] = 70'sd1 <<< 68;
    wwv = ww.min;
    `checkq1(wwv, -70'sd5);
    wwv = ww.max;
    `checkq1(wwv, 70'sd1 <<< 68);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
