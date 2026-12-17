// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A value assigned to an argument passed by reference, or to a variable one aliases, is read
// through another reference to it before it is assigned again (IEEE 1800-2023 13.5.2)
module t;
  int q[$];
  int g;
  int seen;
  task automatic change(ref int x, ref int u[$], output int s);
    x = 51;
    s = u[0];
    x = 53;
  endtask
  task automatic viaConst(ref int w, const ref int r, output int s);
    w = 61;
    s = r;
    w = 63;
  endtask
  initial begin
    q.push_back(42);
    change(q[0], q, seen);
    `checkd(seen, 51);
    `checkd(q[0], 53);
    viaConst(g, g, seen);
    `checkd(seen, 61);
    `checkd(g, 63);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
