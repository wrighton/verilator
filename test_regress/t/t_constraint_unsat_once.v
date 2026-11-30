// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unsatisfiable foreach is reported once, though it has a constraint per element
class Elems;
  rand bit [3:0] q[4];
  constraint c_elems {
    foreach (q[i]) q[i] < 4'd2;
    unique {q};
  }
endclass

// Two constraints on one line are both reported
class Pair;
  rand int x;
  constraint c_pair {x > 10; x < 5;}
endclass

module t;
  initial begin
    automatic Elems elems = new;
    automatic Pair pair = new;
    bit [3:0] d[];
    int ok;

    ok = elems.randomize();
    `checkd(ok, 0);
    ok = pair.randomize();
    `checkd(ok, 0);
    d = new[3];
    ok = std::randomize(d) with {
      foreach (d[i]) d[i] < 4'd2;
      unique {d};
    };
    `checkd(ok, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
