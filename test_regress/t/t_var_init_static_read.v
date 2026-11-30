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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
