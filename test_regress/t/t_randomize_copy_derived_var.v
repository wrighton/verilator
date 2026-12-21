// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() of a shallow copy (IEEE 1800-2023 8.12) solves the variables of the copy, not
// those of the object copied, also for variables of a base class that only a derived class
// constrains, whichever order the classes are declared in

class Base;
  rand bit [7:0] v;
  rand bit [7:0] q;
  constraint cq {q == 5;}
endclass

class Mid extends Base;
  rand bit [7:0] m;
  constraint cm {m == 3;}
endclass

class Leaf extends Mid;
  constraint c {v == 10;}
endclass

// Declared derived first
typedef class RevBase;
class RevLeaf extends RevBase;
  constraint c {v == 10;}
endclass

class RevBase;
  rand bit [7:0] v;
  rand bit [7:0] q;
  constraint cq {q == 5;}
endclass

module t;
  initial begin
    automatic Base bs = new;
    automatic Base bc;
    automatic Mid md = new;
    automatic Mid mc;
    automatic Leaf lf = new;
    automatic Leaf lc;
    automatic RevBase rb = new;
    automatic RevBase rc;
    automatic RevLeaf rl = new;
    automatic int ok;
    automatic int changed = 0;
    ok = lf.randomize();
    `checkd(ok, 1);
    ok = rl.randomize();
    `checkd(ok, 1);
    ok = bs.randomize();
    `checkd(ok, 1);
    ok = md.randomize();
    `checkd(ok, 1);
    ok = rb.randomize();
    `checkd(ok, 1);
    repeat (10) begin
      bs.v = 44;
      bc = new bs;
      ok = bc.randomize();
      `checkd(ok, 1);
      `checkd(bc.q, 5);
      `checkd(bs.v, 44);
      if (bc.v != 44)++changed;
      md.v = 45;
      md.q = 46;
      mc = new md;
      ok = mc.randomize();
      `checkd(ok, 1);
      `checkd(mc.q, 5);
      `checkd(mc.m, 3);
      `checkd(md.v, 45);
      `checkd(md.q, 46);
      lf.v = 47;
      lc = new lf;
      ok = lc.randomize();
      `checkd(ok, 1);
      `checkd(lc.v, 10);
      `checkd(lc.m, 3);
      `checkd(lf.v, 47);
      rb.v = 48;
      rc = new rb;
      ok = rc.randomize();
      `checkd(ok, 1);
      `checkd(rc.q, 5);
      `checkd(rb.v, 48);
    end
    // The copy's own variable is randomized
    `checkd(changed > 0, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
