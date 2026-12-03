// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A random index into an array not randomized, selecting a value that is not integral, as a
// class handle compared other than with null, a string member of an object, or a queue: while
// such a constraint is active, randomize() returns 0; disabled, the class solves the rest
class Item;
  int v;
  string name;
endclass

class C;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  rand int x;
  constraint c {a[k] == h;}
  constraint cx {x inside {[1 : 9]};}
endclass

class S;
  Item objs[4];
  rand int j;
  rand int x;
  constraint c {
    j inside {[0 : 3]};
    objs[j].name == "c";
  }
  constraint cx {x inside {[1 : 9]};}
  function new();
    foreach (objs[i]) begin
      objs[i] = new;
      objs[i].name = i == 3 ? "c" : "y";
    end
  endfunction
endclass

class Q;
  rand bit [7:0] fq[$];
  bit [7:0] r[4][$];
  rand int m;
  rand int x;
  constraint c {
    m inside {[0 : 3]};
    fq.size() == 2;
    fq == r[m];
  }
  constraint cx {x inside {[1 : 9]};}
  function new();
    foreach (r[i]) r[i] = '{8'(i), 8'(i + 1)};
  endfunction
endclass

module t;
  initial begin
    automatic C c = new;
    automatic S s = new;
    automatic Q q = new;
    int ok;

    c.h = new;
    c.a[2] = c.h;
    ok = c.randomize();
    `checkd(ok, 0);
    c.c.constraint_mode(0);
    ok = c.randomize();
    `checkd(ok, 1);
    `checkd(c.x inside {[1 : 9]}, 1);
    c.c.constraint_mode(1);
    ok = c.randomize();
    `checkd(ok, 0);

    ok = s.randomize();
    `checkd(ok, 0);
    s.c.constraint_mode(0);
    ok = s.randomize();
    `checkd(ok, 1);
    `checkd(s.x inside {[1 : 9]}, 1);

    ok = q.randomize();
    `checkd(ok, 0);
    q.c.constraint_mode(0);
    ok = q.randomize();
    `checkd(ok, 1);
    `checkd(q.x inside {[1 : 9]}, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
