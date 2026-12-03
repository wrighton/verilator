// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A copy of an object with a 'disable soft' under a guard reading random variables solves
// with its own state once the original is freed

class Cls;
  rand bit [7:0] x;
  rand bit en;
  constraint c_soft { soft x == 3; }
  constraint c_dis { if (en) disable soft x; }
endclass

module t;
  initial begin
    automatic Cls orig = new;
    automatic Cls copy;
    int ok;
    ok = orig.randomize();
    `checkd(ok, 1);
    copy = new orig;
    orig = null;
    #1;
    repeat (20) begin
      ok = copy.randomize();
      `checkd(ok, 1);
      if (!copy.en) `checkd(copy.x, 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
