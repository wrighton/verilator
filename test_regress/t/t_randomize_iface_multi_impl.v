// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of rand handles of interface classes are randomized also when their class
// extends another class or implements several interface classes, and no randomize() of
// that class is called directly

interface class IA;
  pure virtual function int getA();
endclass

interface class IB;
  pure virtual function int getB();
endclass

interface class IC extends IA;
endclass

interface class IX;
endclass

class Base;
  rand bit [6:0] a;
  constraint c_a {a inside {[7 : 31]};}
endclass

// Extends a class and implements two interface classes
class Both extends Base implements IA, IB;
  rand bit [14:0] b;
  bit bad;
  constraint c_b {
    b == 15'(a) + 15'd257;
    bad -> b == 15'd0;  // Contradicts c_b when bad
  }
  virtual function int getA();
    return int'(a);
  endfunction
  virtual function int getB();
    return int'(b);
  endfunction
endclass

// Implements two interface classes, the second reached through a handle
class Two implements IA, IB;
  rand bit [3:0] t;
  constraint c_t {t > 4'd10;}
  virtual function int getA();
    return int'(t);
  endfunction
  virtual function int getB();
    return int'(t);
  endfunction
endclass

// Implements two interface classes, reached only through the second, its first not a type of
// rand handles
class Sec implements IX, IB;
  rand bit [3:0] s;
  constraint c_s {s == 4'd6 || s == 4'd9;}
  virtual function int getB();
    return int'(s);
  endfunction
endclass

// Implements an interface class extending another
class Ext implements IC;
  rand bit [3:0] e;
  constraint c_e {e < 4'd3;}
  virtual function int getA();
    return int'(e);
  endfunction
endclass

class Holder;
  rand IA aa;
  rand IB bb;
  rand IB tb;
  rand IA ea;
  rand IB sb;
  rand bit [3:0] k;
  constraint c_k {k == 4'd5;}
endclass

class ArrayHolder;
  rand IA aa[3:1];
  rand IB bb[0:1];
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic ArrayHolder ah = new;
    automatic Both b1 = new;
    automatic Both b2 = new;
    automatic Two t1 = new;
    automatic Ext e1 = new;
    automatic Sec s1 = new;
    int ok;
    int changes;
    int last;
    changes = 0;
    last = -1;
    h.aa = b1;
    h.bb = b1;
    h.tb = t1;
    h.ea = e1;
    h.sb = s1;
    repeat (16) begin
      b1.a = 0;
      b1.b = 0;
      t1.t = 0;
      e1.e = 4'd7;
      s1.s = 4'd0;
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(b1.a inside {[7 : 31]}, 1);
      `checkd(int'(b1.b), int'(b1.a) + 257);
      `checkd(t1.t > 4'd10, 1);
      `checkd(e1.e < 4'd3, 1);
      `checkd(s1.s == 4'd6 || s1.s == 4'd9, 1);
      `checkd(h.k, 5);
      if (int'(b1.a) != last) changes++;
      last = int'(b1.a);
    end
    `checkd(changes > 4, 1);
    // A contradiction fails randomize(), leaving the values as they were
    b1.bad = 1'b1;
    b1.a = 7'd9;
    b1.b = 15'd3;
    h.k = 4'd1;
    ok = h.randomize();
    `checkd(ok, 0);
    `checkd(b1.a, 9);
    `checkd(b1.b, 3);
    // The holder's own solved value is not restored yet on such a failure: a row to flip to 1
    // when restoring rand values on a failed randomize() of a member object comes to this line
    `checkd(h.k, 5);
    b1.bad = 1'b0;
    // Fixed arrays of interface handles, of different classes, one object through two
    ah.aa[3] = b1;
    ah.aa[2] = t1;
    ah.aa[1] = b2;
    ah.bb[0] = b2;
    ah.bb[1] = b1;
    changes = 0;
    last = -1;
    repeat (16) begin
      b1.a = 0;
      b2.a = 0;
      t1.t = 0;
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(int'(b1.b), int'(b1.a) + 257);
      `checkd(int'(b2.b), int'(b2.a) + 257);
      `checkd(b2.a inside {[7 : 31]}, 1);
      `checkd(t1.t > 4'd10, 1);
      if (int'(b2.a) != last) changes++;
      last = int'(b2.a);
    end
    `checkd(changes > 4, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
