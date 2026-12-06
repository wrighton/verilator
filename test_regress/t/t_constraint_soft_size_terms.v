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

// References in a soft constraint under different conditions, in force where the soft
// constraint holds and one of the conditions does
class SoftConds;
  rand bit q[$];
  bit x;
  bit hard3;
  constraint c {
    soft ((x ? q.size() == 1 : q.size() != 1) && (x ? q.size() < 2 : q.size() != 1));
    hard3 -> q.size() == 3;
  }
endclass

// A reference in a soft constraint in force under it alone, and one under a condition too, in
// force where the soft constraint holds
class AlwaysMix;
  rand bit q[$];
  bit x;
  constraint c {soft (q.size() == 3 && (x ? q.size() == 2 : 1));}
endclass

// References in a soft constraint under different conditions, removed with it by a later
// 'disable soft' of a variable it reads, so the size is kept
class SoftCondsDisabled;
  rand bit q[$];
  rand bit a;
  bit x;
  constraint c_soft {soft (a && (x ? q.size() == 1 : q.size() == 2));}
  constraint c_disable {disable soft a;}
endclass

`ifdef VERILATOR
// A soft constraint under a condition calling a function with side effects, evaluated once.
// IEEE 1800-2023 18.5.12 forbids such side effects, Verilator tolerates them; counting calls is
// the only way to see that the condition is not copied.
class Forced;
  rand bit q[$];
  int calls;
  function bit tick();
    ++calls;
    return 1'b1;
  endfunction
  constraint c {if (tick()) soft (q.size() == 3 && q.size() != 4);}
endclass
`endif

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
    begin
      automatic SoftConds sc = new;
      sc.x = 1'b1;
      randomize_result = sc.randomize();
      `checkd(randomize_result, 1);
      `checkd(sc.q.size(), 1);
      sc.x = 1'b0;
      repeat (8) begin
        randomize_result = sc.randomize();
        `checkd(randomize_result, 1);
        `checkd(sc.q.size() != 1, 1'b1);
      end
      sc.x = 1'b1;
      sc.hard3 = 1'b1;
      randomize_result = sc.randomize();
      `checkd(randomize_result, 1);
      `checkd(sc.q.size(), 3);
    end
    begin
      automatic AlwaysMix am = new;
      am.x = 1'b0;
      randomize_result = am.randomize();
      `checkd(randomize_result, 1);
      `checkd(am.q.size(), 3);
    end
    begin
      automatic SoftCondsDisabled sd = new;
      sd.q = '{0, 1, 0};
      sd.x = 1'b1;
      randomize_result = sd.randomize();
      `checkd(randomize_result, 1);
      `checkd(sd.q.size(), 3);
    end
`ifdef VERILATOR
    begin
      automatic Forced fo = new;
      randomize_result = fo.randomize();
      `checkd(randomize_result, 1);
      `checkd(fo.q.size(), 3);
      `checkd(fo.calls, 1);
    end
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
