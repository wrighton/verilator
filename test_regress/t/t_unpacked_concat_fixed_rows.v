// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The rows of a fixed-size array spliced into a queue or dynamic array are given by position
// without converting each element

module t;
  initial begin
    int f[2][0:1];
    int tq[$][1:0];
    int td[][1:0];
    f[0] = '{1, 2};
    f[1] = '{3, 4};
    tq = {f};
    `checkh(tq[0][1], 1);
    `checkh(tq[0][0], 2);
    `checkh(tq[1][1], 3);
    td = {f};
    `checkh(td[1][0], 4);
    begin
      typedef int f2_t[2][0:1];
      f2_t tf;
      tf[0] = '{5, 6};
      tf[1] = '{7, 8};
      tq = {tf};
      `checkh(tq[0][1], 5);
      `checkh(tq[1][0], 8);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
