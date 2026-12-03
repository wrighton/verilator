// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Many soft constraints, half of them in conflict with hard ones, each sent to the solver
// once (see the .py)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  rand bit [15:0] a[72];
  rand bit [15:0] b[4];
  constraint c_hard {
    foreach (b[j]) b[j] < 16'd10;
    foreach (a[i]) if (i % 2 == 0) a[i] < 16'd1000;
  }
  constraint c_soft {
    foreach (a[i]) soft a[i] == 16'd5000 + 16'(i) + b[0] + b[1] + b[2] + b[3];
  }
endclass

// Many softs that each fit, but only some together: the checks that some of them can still
// hold each set aside few, so they stop early (see the .py)
class Some;
  rand bit [79:0] a;
  constraint c_hard {$countones(a) <= 24;}
  constraint c_soft {foreach (a[i]) soft a[i] == 1'b1;}
endclass

module t;
  int randomize_result;
  initial begin
    automatic Cls obj = new;
    randomize_result = obj.randomize();
    `checkd(randomize_result, 1);
    foreach (obj.a[i]) begin
      if (i % 2 == 0) `checkd(obj.a[i] < 16'd1000, 1)
      else `checkd(obj.a[i], 16'd5000 + 16'(i) + obj.b[0] + obj.b[1] + obj.b[2] + obj.b[3])
    end
    begin
      automatic Some some = new;
      randomize_result = some.randomize();
      `checkd(randomize_result, 1);
      // As many as can hold, of the highest priority
      `checkd(some.a, 80'hff_ffff)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
