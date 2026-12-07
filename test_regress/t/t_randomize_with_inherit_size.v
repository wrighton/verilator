// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// randomize() and randomize() with on a class whose base class sizes an array,
// lowered before the base class itself is visited

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  rand bit [3:0] q[$];
  rand bit [3:0] d[];
  constraint c_q { q.size() inside {[1:4]}; }
  constraint c_d { d.size() == 2; }
endclass

class Mid extends Base;
  rand bit [3:0] m[$];
  constraint c_m { m.size() == q.size() + 1; }
endclass

class Leaf extends Mid;
  rand bit [2:0] x;
endclass

// A base class constraining the elements of an array and randomized itself, so lowered before
// the derived class sizing the array
class EBase;
  rand int q[$];
  rand int x;
  constraint c_e { foreach (q[i]) q[i] == 7; }
endclass

class EDer extends EBase;
  rand bit [2:0] y;
  constraint c_len { q.size() == 2; }
endclass

// The same with a base class reading only the size, so the derived class's randomize() solves
// once
class SBase;
  rand int q[$];
  rand int x;
  constraint c_s { x < q.size(); }
endclass

class SDer extends SBase;
  constraint c_len { q.size() == 2; }
endclass

// A base class making the elements of an array distinct and randomized itself, so lowered
// before the derived class sizing the array, whose elements are distinct too
class UBase;
  rand bit q[$];
  constraint c_u { unique {q}; }
endclass

class UDer extends UBase;
  constraint c_len { q.size() == 2; }
endclass

class PBase #(int N = 2);
  rand bit [3:0] q[$];
  constraint c_q { q.size() == N; }
endclass

module t;
  // Classes in a module precede the $unit classes
  class InMod extends Base;
    rand bit [2:0] y;
  endclass

  class PDer extends PBase #(3);
    rand bit [2:0] y;
  endclass

  initial begin
    automatic Leaf lf = new;
    automatic Mid md = new;
    automatic InMod im = new;
    automatic PDer pd = new;
    automatic EBase eb = new;
    automatic EDer ed = new;
    automatic SBase sb = new;
    automatic SDer sd = new;
    automatic UBase ub = new;
    automatic UDer ud = new;
    automatic int randomize_result;
    repeat (10) begin
      randomize_result = lf.randomize() with { x == 3; };
      `checkd(randomize_result, 1);
      `checkd(lf.x, 3);
      if (lf.q.size() < 1 || lf.q.size() > 4) `stop;
      `checkd(lf.d.size(), 2);
      `checkd(lf.m.size(), lf.q.size() + 1);
      randomize_result = lf.randomize();
      `checkd(randomize_result, 1);
      if (lf.q.size() < 1 || lf.q.size() > 4) `stop;
      `checkd(lf.m.size(), lf.q.size() + 1);
      randomize_result = md.randomize() with { q.size() == 2; };
      `checkd(randomize_result, 1);
      `checkd(md.q.size(), 2);
      `checkd(md.m.size(), 3);
      `checkd(md.d.size(), 2);
      randomize_result = im.randomize();
      `checkd(randomize_result, 1);
      if (im.q.size() < 1 || im.q.size() > 4) `stop;
      `checkd(im.d.size(), 2);
      randomize_result = pd.randomize();
      `checkd(randomize_result, 1);
      `checkd(pd.q.size(), 3);
      randomize_result = eb.randomize();
      `checkd(randomize_result, 1);
      // Only checked, the base object resizing nothing
      eb.x = 11;
      randomize_result = eb.randomize(null) with { x == 11; };
      `checkd(randomize_result, 1);
      randomize_result = ed.randomize();
      `checkd(randomize_result, 1);
      `checkd(ed.q.size(), 2);
      foreach (ed.q[i]) `checkd(ed.q[i], 7);
      ed.q.delete();
      randomize_result = ed.randomize() with { y == 1; };
      `checkd(randomize_result, 1);
      `checkd(ed.y, 1);
      `checkd(ed.q.size(), 2);
      foreach (ed.q[i]) `checkd(ed.q[i], 7);
      randomize_result = sb.randomize();
      `checkd(randomize_result, 1);
      randomize_result = sd.randomize();
      `checkd(randomize_result, 1);
      `checkd(sd.q.size(), 2);
      `checkd(sd.x < 2, 1'b1);
      randomize_result = ub.randomize();
      `checkd(randomize_result, 1);
      ud.q.delete();
      randomize_result = ud.randomize();
      `checkd(randomize_result, 1);
      `checkd(ud.q.size(), 2);
      `checkd(ud.q[0] != ud.q[1], 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
