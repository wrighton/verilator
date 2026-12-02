// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A read through a null handle by an object reaching objects of its own class, merged into a
// holder through an object of a derived class, fails the call (IEEE 1800-2023 18.5.12), and the
// call succeeds once the handle holds an object

class Chain;
  rand int value;
  rand Chain next;
  Chain alt;  // Not rand: its value is read as state
  constraint c {
    if (next != null) next.value > value;
    alt.value != value;
  }
endclass

class Mid;
  rand Chain n;
  rand int x;
  constraint c {n.value > x;}
endclass

class MidD extends Mid;
  constraint d {x > 0;}
endclass

class Top;
  rand Mid m;
  constraint c {m.x > 10;}
endclass

module t;
  initial begin
    automatic Top top = new;
    automatic MidD mid = new;
    int res;
    top.m = mid;
    mid.n = new;
    mid.n.next = new;
    mid.n.next.alt = new;
    mid.n.next.alt.value = 5;
    mid.x = 17;
    mid.n.value = 123;
    res = top.randomize();
    `checkd(res, 0);
    `checkd(mid.x, 17);
    `checkd(mid.n.value, 123);
    mid.n.alt = new;
    res = top.randomize();
    `checkd(res, 1);
    `checkd(mid.x > 10, 1'b1);
    `checkd(mid.n.value > mid.x, 1'b1);
    `checkd(mid.n.next.value > mid.n.value, 1'b1);
    `checkd(mid.n.alt.value != mid.n.value, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
