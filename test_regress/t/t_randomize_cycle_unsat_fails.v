// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() of an object holding a cycle of rand class handles, of one object holding
// itself or of two objects of two classes holding each other, whose constraints cannot be met
// returns 0 (IEEE 1800-2023 18.6.3), and one whose constraints can be met solves them; each
// object's pre_randomize() runs once a call either way

class N;
  rand N next;
  rand bit [3:0] v;
  bit bad;
  int pres;
  constraint c {next != null -> (bad ? next.v != v : next.v == v);}
  function void pre_randomize();
    ++pres;
  endfunction
endclass

class HoldN;
  rand N a;
  rand bit [3:0] w;
  constraint c {a.v != w;}
endclass

typedef class B;

class A;
  rand B b;
  rand bit [3:0] v;
  int pres;
  constraint c {b != null -> b.v != v;}
  function void pre_randomize();
    ++pres;
  endfunction
endclass

class B;
  rand A a;
  rand bit [3:0] v;
  bit bad;
  int pres;
  constraint c {a != null -> (bad ? a.v == v : a.v != v);}
  function void pre_randomize();
    ++pres;
  endfunction
endclass

class HoldA;
  rand A a;
  rand bit [3:0] w;
  constraint c {a.v != w;}
endclass

module t;
  initial begin
    N n;
    HoldN hn;
    A a;
    B b;
    HoldA ha;
    int res;
    n = new;
    n.next = n;
    hn = new;
    hn.a = n;
    a = new;
    b = new;
    a.b = b;
    b.a = a;
    ha = new;
    ha.a = a;
    // Not met, then met
    for (int bad = 1; bad >= 0; --bad) begin
      repeat (3) begin
        n.bad = bad[0];
        n.pres = 0;
        res = hn.randomize();
        `checkd(res, 1 - bad);
        `checkd(n.pres, 1);
        if (bad == 0) `checkd(n.v != hn.w, 1'b1);
        b.bad = bad[0];
        a.pres = 0;
        b.pres = 0;
        res = ha.randomize();
        `checkd(res, 1 - bad);
        `checkd(a.pres, 1);
        `checkd(b.pres, 1);
        if (bad == 0) `checkd(a.v != b.v && a.v != ha.w, 1'b1);
      end
    end
    // Without the cycles of handles, so the objects are freed
    n.next = null;
    a.b = null;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
