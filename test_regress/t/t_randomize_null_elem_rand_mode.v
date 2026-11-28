// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The members of these objects have a rand_mode, which a constraint reading them through a
// handle checks, and which a null handle has not
class Obj;
  rand bit [6:0] x;
endclass

// Read through an element of a rand array of handles
class Element;
  rand Obj es[2];
  constraint c_e {es[0].x > 7'd3;}
  function new;
    foreach (es[i]) es[i] = new;
  endfunction
endclass

// Read through each element
class Each;
  rand Obj es[3];
  constraint c_each {foreach (es[i]) es[i].x > 7'd3;}
  function new;
    foreach (es[i]) es[i] = new;
  endfunction
endclass

// Read through an element of a member object's array
class Holder;
  rand Obj es[1];
  function new;
    es[0] = new;
  endfunction
endclass
class Outer;
  rand Holder h;
  constraint c_h {h.es[0].x == 7'd42;}
  function new;
    h = new;
  endfunction
endclass

module t;
  initial begin
    automatic Obj other = new;
    automatic Element e = new;
    automatic Each each = new;
    automatic Outer outer = new;
    Obj keep;
    int ok;
    // Gives the members of Obj a rand_mode
    other.x.rand_mode(0);

    keep = e.es[0];
    e.es[0] = null;
    ok = e.randomize();
    `checkd(ok, 0);
    e.es[0] = keep;
    ok = e.randomize();
    `checkd(ok, 1);
    `checkd(e.es[0].x > 7'd3, 1'b1);

    keep = each.es[2];
    each.es[2] = null;
    ok = each.randomize();
    `checkd(ok, 0);
    each.es[2] = keep;
    ok = each.randomize();
    `checkd(ok, 1);
    foreach (each.es[i]) `checkd(each.es[i].x > 7'd3, 1'b1);

    ok = outer.randomize();
    `checkd(ok, 1);
    `checkd(outer.h.es[0].x, 7'd42);
    outer.h.es[0].x.rand_mode(0);
    outer.h.es[0].x = 7'd42;
    ok = outer.randomize();
    `checkd(ok, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
