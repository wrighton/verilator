// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Guards comparing elements of rand handle arrays with null. Constraints on the members of
// such elements are not supported yet, also with every element set, so randomize() fails;
// with the support of those, each call here returns 1.

class Obj;
  rand bit [5:0] x;
endclass

class Queue;
  rand Obj q[$];
  constraint c_q {foreach (q[i]) if (q[i] != null) q[i].x > 6'd20;}
endclass

class Fixed;
  rand Obj f[2];
  constraint c_f {foreach (f[i]) if (f[i] != null) f[i].x > 6'd30;}
endclass

module t;
  initial begin
    automatic Queue qh = new;
    automatic Fixed fh = new;
    automatic Obj o = new;
    int ok;
    qh.q.push_back(null);
    qh.q.push_back(o);
    ok = qh.randomize();
    `checkd(ok, 0);
    fh.f[1] = new;
    ok = fh.randomize();
    `checkd(ok, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
