// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints selecting through rand members of the containing class's type
class Node;
  rand int v;
  rand Node next;
  constraint c1 {v < 9;}
  constraint c2 {next.v > v;}
endclass

// The same reached from a container
class List;
  rand Node head;
  constraint c {head.v < 5;}
endclass

// A member of a class derived from the containing class
typedef class DNode;
class BNode;
  rand int v;
  rand DNode d;
  constraint c {d.v > 0;}
endclass

class DNode extends BNode;
endclass

// A member of the containing class's type, deeper in a container
class Inner;
  rand int v;
  rand Inner next;
  constraint c {next.v > v;}
endclass

class Mid;
  rand Inner inr;
endclass

class Outer;
  rand Mid m;
  constraint c {m.inr.v < 5;}
endclass

module t;
  initial begin
    automatic Node n = new;
    automatic List l = new;
    automatic BNode b = new;
    automatic Outer o = new;
    int res;
    // The last object of a chain reads through its null handle, so randomize() fails
    // (IEEE 1800-2023 18.5.12) and keeps the values
    n.next = new;
    n.v = 3;
    res = n.randomize();
    `checkd(res, 0);
    `checkd(n.v, 3);
    // A cycle back to the object: next.v > v of itself is unsatisfiable
    n.next = n;
    res = n.randomize();
    `checkd(res, 0);
    l.head = new;
    l.head.next = new;
    res = l.randomize();
    `checkd(res, 0);
    o.m = new;
    o.m.inr = new;
    o.m.inr.next = new;
    res = o.randomize();
    `checkd(res, 0);
    // An object of a derived class holding itself: d.v > 0 of each holds with its own v
    b.d = new;
    b.d.d = b.d;
    repeat (10) begin
      res = b.randomize();
      `checkd(res, 1);
      `checkd(b.d.v > 0, 1'b1);
    end
    // Free the objects holding themselves
    n.next = null;
    b.d.d = null;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
