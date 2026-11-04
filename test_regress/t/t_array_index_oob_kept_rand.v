// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Array elements selected in constraints and randomize() arguments
class Cls;
  rand logic [6:0] a[3];
  rand int i;
  constraint c {
    i == 5;
    a[1] == 7;
    a[i] == 0;
  }
endclass

class Nested;
  rand int unsigned a[3];
  rand int unsigned i;
  constraint c {
    i == 1;
    a[0] == 0;
    a[1] == 1;
    a[2] == 2;
    a[a[a[a[i]]]] == 1;
  }
endclass

// A signed index into an array with a negative bound
class Signed;
  rand int a[-2:5];
  bit signed [2:0] i = -1;
  constraint c {
    a[i] == 7;
    foreach (a[k]) a[k] inside {[0 : 6]} || k == int'(i);
  }
endclass

module t;
  int a[4] = '{10, 11, 12, 13};
  int i;
  initial begin
    Cls c;
    Nested n;
    Signed s;
    int ok;
    c = new;
    ok = c.randomize();
    `checkd(ok, 0);
    n = new;
    ok = n.randomize();
    `checkd(ok, 1);
    s = new;
    ok = s.randomize();
    `checkd(ok, 1);
    `checkd(s.a[-1], 7);
`ifdef VERILATOR
    // Elements as std::randomize() arguments, an extension
    i = 1;
    ok = std::randomize(a[i]) with {a[i] == 23;};
    `checkd(ok, 1);
    `checkd(a[1], 23);
    ok = std::randomize(a[32'd1]) with {a[32'sd1] == 24;};
    `checkd(ok, 1);
    `checkd(a[1], 24);
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
