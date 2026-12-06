// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define T1(n) q.size() != (n) &&
`define T10(n) `T1(n + 0) `T1(n + 1) `T1(n + 2) `T1(n + 3) `T1(n + 4) `T1(n + 5) `T1(n + 6) `T1(n + 7) `T1(n + 8) `T1(n + 9)
`define T100(n) `T10(n + 0) `T10(n + 10) `T10(n + 20) `T10(n + 30) `T10(n + 40) `T10(n + 50) `T10(n + 60) `T10(n + 70) `T10(n + 80) `T10(n + 90)
// verilog_format: on

// A soft constraint reading the size of an array 800 times, kept, so the size is none of those
// it excludes
class C;
  rand bit q[$];
  // verilog_format: off
  constraint c_soft {soft (`T100(1) `T100(101) `T100(201) `T100(301) `T100(401) `T100(501) `T100(601) `T100(701) 1);}
  // verilog_format: on
endclass

// Two references in a soft constraint, then one in a hard constraint, in force under it alone
class SoftThenHard;
  rand bit q[$];
  constraint c {
    soft (q.size() == 2 && q.size() == 3);
    q.size() == 4;
  }
endclass

// A reference under a condition, then one under none, in force always
class CondThenAll;
  rand bit q[$];
  bit en;
  constraint c {
    if (en) q.size() == 2;
    q.size() == 4;
  }
endclass

module t;
  initial begin
    automatic C c = new;
    automatic SoftThenHard sh = new;
    automatic CondThenAll ca = new;
    automatic int randomize_result;
    c.q = '{0, 1, 0};
    randomize_result = c.randomize();
    `checkd(randomize_result, 1);
    `checkd(c.q.size() == 0 || c.q.size() > 800, 1'b1);
    randomize_result = sh.randomize();
    `checkd(randomize_result, 1);
    `checkd(sh.q.size(), 4);
    ca.q = '{0, 1, 0};
    randomize_result = ca.randomize();
    `checkd(randomize_result, 1);
    `checkd(ca.q.size(), 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
