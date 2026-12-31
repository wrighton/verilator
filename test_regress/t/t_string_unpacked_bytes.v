// DESCRIPTION: Verilator: String literals assigned to unpacked arrays of bytes
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2014 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // IEEE 1800-2023 5.9: a string literal assigned to an unpacked array of bytes is left justified
  byte unpack1[0:4];
  byte unpack2[4:0];

  initial begin
    unpack1 = "ab";
    `checkh(unpack1[0], "a");
    `checkh(unpack1[1], "b");
    `checkh(unpack1[2], 8'h0);
    `checkh(unpack1[3], 8'h0);
    `checkh(unpack1[4], 8'h0);
    unpack2 = "abc";
    `checkh(unpack2[4], "a");
    `checkh(unpack2[3], "b");
    `checkh(unpack2[2], "c");
    `checkh(unpack2[1], 8'h0);
    `checkh(unpack2[0], 8'h0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
