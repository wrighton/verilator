// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pkg;
  int pkg_hits;
  int same;
endpackage

package pkg2;
  int same;
endpackage

class Other;
  static int other_hits;
  static int same;
endclass

class Base;
  int hits;
  int sum;
  static int static_hits;
  function void add(int value);
    sum += value;
  endfunction
endclass

class Mid extends Base;
endclass

// Productions of methods of a class two levels below the class declaring the members
class Derived extends Mid;
  int own;

  task automatic bump(ref int value);
    value += 1000;
  endtask

  task body();
    randsequence(MAIN)
      MAIN: WRITE READ THIS SUPER STATIC ARGS;
      WRITE: { hits++; };
      READ: { own = hits; };
      THIS: { this.hits += 10; };
      SUPER: { super.hits += 100; };
      STATIC: { static_hits++; Base::static_hits++; Other::other_hits++; pkg::pkg_hits++; };
      ARGS: { add(hits); bump(hits); };
    endsequence
  endtask

  task join_body();
    randsequence(MAIN)
      MAIN: rand join J1 J2;
      J1: { hits++; };
      J2: { hits++; };
    endsequence
  endtask

  task prod_args_body();
    randsequence(MAIN)
      MAIN: P(hits) P(own);
      void P(int value): { sum += value; };
    endsequence
  endtask
endclass

// Different variables of one name, in a production that is called recursively
class Same;
  int same;

  task body(int count);
    int same;
    same = count;
    randsequence(MAIN)
      MAIN: { same += 10; this.same += same; } if (this.same < 100) MAIN;
    endsequence
    `checkd(same, count + 40);
  endtask
endclass

module t;
  int same;

  initial begin
    Same o;
    o = new;
    same = 1;
    pkg::same = 2;
    pkg2::same = 3;
    Other::same = 4;
    randsequence(MAIN)
      MAIN: {
        same += 10;
        pkg::same += 20;
        pkg2::same += 30;
        Other::same += 40;
      } if (same < 30) MAIN;
    endsequence
    `checkd(same, 31);
    `checkd(pkg::same, 62);
    `checkd(pkg2::same, 93);
    `checkd(Other::same, 124);
    o.body(5);
    `checkd(o.same, 120);
  end

  initial begin
    Derived d;
    d = new;
    d.body();
    `checkd(d.own, 1);
    `checkd(d.hits, 1111);
    `checkd(d.sum, 111);
    `checkd(Base::static_hits, 2);
    `checkd(Other::other_hits, 1);
    `checkd(pkg::pkg_hits, 1);
    d.join_body();
    `checkd(d.hits, 1113);
    d.prod_args_body();
    `checkd(d.sum, 1225);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
