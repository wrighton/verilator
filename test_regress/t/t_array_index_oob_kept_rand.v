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

module t;
  int a[4] = '{10, 11, 12, 13};
  int i;
  initial begin
    Cls c;
    Nested n;
    i = 1;
    `checkd(std::randomize(a[i]) with {a[i] == 23;}, 1);
    `checkd(a[1], 23);
    `checkd(std::randomize(a[32'd1]) with {a[32'sd1] == 24;}, 1);
    `checkd(a[1], 24);
    c = new;
    `checkd(c.randomize(), 0);
    n = new;
    `checkd(n.randomize(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
