// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable read before its initial value is set, as by the function setting another
// variable's initial value, holds the default value of its type, not what its memory held (the
// standard leaves that value undefined); the model is built in storage that is not zero (see
// the .cpp)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end
// verilog_format: on

// A static table filled once by the function setting a static guard's initial value
class Table;
  static bit names[string];
  static int count;
  static bit filled = fill();
  static function bit fill();
    if (filled) return 1;
    filled = 1;
    names["RW"] = 1;
    names["RO"] = 1;
    count = names.num();
    return 1;
  endfunction
endclass

package pkg;
  class Table;
    static int count;
    static bit [6:0] filled = fill();
    static function bit [6:0] fill();
      if (filled != 7'd0) return filled;
      count = 3;
      return 7'd5;
    endfunction
  endclass
endpackage

class Outer;
  class Inner;
    static int count;
    static bit filled = fill();
    static function bit fill();
      if (filled) return 1;
      count = 4;
      return 1;
    endfunction
  endclass
endclass

// An object's member read by the initial value of a member before it
class Obj;
  bit early = peek();
  bit [6:0] later = 7'd6;
  function bit peek();
    return later != 7'd0;
  endfunction
endclass

// A derived object's members read by a virtual method its base's constructor calls, before
// their initial values are set
class Base;
  int sk;
  int sj;
  bit [6:0] sb;
  logic [5:0] sl;
  virtual function void peek();
  endfunction
  function new();
    peek();
  endfunction
endclass

class Derived extends Base;
  int k;
  int j = 5;
  bit [6:0] b = 7'd3;
  logic [5:0] l;
  virtual function void peek();
    sk = k;
    sj = j;
    sb = b;
    sl = l;
  endfunction
endclass

// A derived object's members written by a virtual method its base's constructor calls, which
// then take their initial values, or their default values where they have none
class SetBase;
  virtual function void set();
  endfunction
  function new();
    set();
  endfunction
endclass

class SetDerived extends SetBase;
  int k;
  logic [3:0] q;
  int j = 5;
  virtual function void set();
    k = 7;
    q = 4'h9;
    j = 8;
  endfunction
endclass

// An initial value reading a member set later, which holds what the base's constructor wrote,
// or else its default value
class OrderDerived extends SetBase;
  int a = getb() + 1;
  int b = 5;
  int c = getd() + 1;
  int d = 6;
  function int getb();
    return b;
  endfunction
  function int getd();
    return d;
  endfunction
  virtual function void set();
    b = 7;
  endfunction
endclass

// Likewise through a middle class passing a member of its own to its base's constructor
class Root;
  int seen;
  virtual function int get();
    return 0;
  endfunction
  function new(int arg);
    seen = get() + arg;
  endfunction
endclass

class Mid extends Root;
  int m = 7;
  function new();
    super.new(m);
  endfunction
endclass

class Leaf extends Mid;
  int n;
  int o = 9;
  virtual function int get();
    return n + o;
  endfunction
endclass

// A function's static variable, set by the function another module's variables call to set
// their initial values
module sub;
  function automatic int next();
    static int calls = 0;
    calls++;
    return calls;
  endfunction
endmodule

module t;
  sub u ();
  int first = u.next();
  int second = u.next();

  int count;
  bit filled = fill();
  function bit fill();
    if (filled) return 1;
    count = 7;
    return 1;
  endfunction

  initial begin
    Obj obj;
    obj = new;
    `checkd(Table::filled, 1'b1);
    `checkd(Table::names.exists("RW"), 1);
    `checkd(Table::count, 2);
    `checkd(pkg::Table::filled, 7'd5);
    `checkd(pkg::Table::count, 3);
    `checkd(Outer::Inner::count, 4);
    `checkd(obj.early, 1'b0);
    `checkd(obj.later, 7'd6);
    `checkd(count, 7);
    `checkd(first + second, 3);
    begin
      Derived d;
      d = new;
      `checkd(d.sk, 0);
      `checkd(d.sj, 0);
      `checkd(d.sb, 7'd0);
      if (!($isunknown(d.sl) || d.sl == 6'd0)) `stop;
      `checkd(d.j, 5);
      `checkd(d.b, 7'd3);
    end
    begin
      SetDerived sd;
      sd = new;
      `checkd(sd.k, 0);
      if (!($isunknown(sd.q) || sd.q == 4'h0)) `stop;
      `checkd(sd.j, 5);
    end
    begin
      OrderDerived od;
      od = new;
      `checkd(od.a, 8);
      `checkd(od.b, 5);
      `checkd(od.c, 1);
      `checkd(od.d, 6);
    end
    begin
      Leaf lf;
      lf = new;
      `checkd(lf.seen, 0);
      `checkd(lf.m, 7);
      `checkd(lf.o, 9);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
