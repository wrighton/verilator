// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process calling, through an import, a public task that suspends and makes a process of its
// own for a task it calls, draws from its own random stream once the call returns
// (IEEE 1800-2023 18.14.1)

module t;
  int unsigned drawn;
  bit fDone;

  task automatic g();
    process p;
    p = process::self();
    drawn = $urandom;
  endtask

  // verilator lint_off UNOPTPUBLIC
  task f;
    /*verilator public*/
    #1;
    g();
    fDone = 1;
  endtask
  // verilator lint_on UNOPTPUBLIC

  import "DPI-C" context function void c_call_f();

  initial begin
    process p;
    int unsigned stream[8];
    int unsigned got1;
    int unsigned got2;
    int offset;
    #1;
    p = process::self();
    p.srandom(42);
    foreach (stream[i]) stream[i] = $urandom;
    p.srandom(42);
    c_call_f();
    got1 = $urandom;
    got2 = $urandom;
    offset = -1;
    for (int i = 0; i < 7; ++i) if (stream[i] == got1 && stream[i+1] == got2) offset = i;
    #5;
    `checkd(offset >= 0, 1);
    `checkd(fDone, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
