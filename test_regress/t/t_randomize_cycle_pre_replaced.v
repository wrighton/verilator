// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object a pre_randomize() puts in a cycle of rand class handles, after the pre-randomize
// phase passed the handle holding it, has its own pre_randomize() called in the call (IEEE
// 1800-2023 18.6.1), once, also where the call then fails, and that of the object it replaced
// once too

typedef class Top;
typedef class Branch;
typedef class B;

class C;
  rand B back;
  rand bit [6:0] v;
endclass

class B;
  rand C child;
  rand bit [6:0] v;
  constraint c {v == 7'd13;}
  function new;
    child = new;
    child.back = this;
  endfunction
endclass

class Leaf;
  rand Branch back;
  Top owner;
  bit change;
  int pres;
  function void pre_randomize();
    ++pres;
    if (change) owner.b = new;
  endfunction
endclass

class Branch;
  rand Leaf leaf;
endclass

class Change;
  Top owner;
  function void pre_randomize();
    owner.branch.leaf = new;
    owner.branch.leaf.back = owner.branch;
    owner.branch.leaf.owner = owner;
    owner.branch.leaf.change = 1;
  endfunction
endclass

class Gate;
  rand bit [6:0] v;
  bit bad;
  constraint c {bad -> v == 7'd1 && v == 7'd2;}
endclass

class Top;
  rand B b;
  rand Branch branch;
  rand Change change;
  rand Gate gate;
  function new;
    b = new;
    branch = new;
    branch.leaf = new;
    branch.leaf.back = branch;
    change = new;
    change.owner = this;
    gate = new;
  endfunction
endclass

module t;
  initial begin
    Top top;
    B oldB;
    Leaf oldLeaf;
    int ok;
    // Failing, and succeeding
    for (int bad = 1; bad >= 0; --bad) begin
      top = new;
      top.gate.bad = bad[0];
      oldB = top.b;
      oldLeaf = top.branch.leaf;
      ok = top.randomize();
      `checkd(ok, 1 - bad);
      `checkd(oldLeaf.pres, 1);
      `checkd(top.branch.leaf != oldLeaf, 1'b1);
      `checkd(top.branch.leaf.pres, 1);
      `checkd(top.b != oldB, 1'b1);
      // Without the cycles of handles, so the objects are freed
      top.b.child.back = null;
      oldB.child.back = null;
      top.branch.leaf.back = null;
      top.branch.leaf.owner = null;
      oldLeaf.back = null;
      top.change.owner = null;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
