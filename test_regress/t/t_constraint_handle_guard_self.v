// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.5.12 example: a rand handle of the class's own type compared in a guard is
// not supported yet, so randomize() fails

class SList;
  rand int n;
  rand SList next;
  constraint sort {if (next != null) n < next.n;}
endclass

module t;
  initial begin
    automatic SList head = new;
    int res;
    head.next = new;
    res = head.randomize();
    `checkd(res, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
