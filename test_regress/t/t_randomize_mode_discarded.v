// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A rand_mode() or constraint_mode() call whose value is not used still evaluates the object
// it is called on (IEEE 1800-2023 13.4.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Inner;
  rand bit [6:0] v;
endclass

class Obj;
  rand bit [6:0] y;
  Inner h = new;
  constraint c {y > 7'd3;}
endclass

class Getter;
  static Obj obj;
  static Obj objs[2];
  static int calls;
  static int indexes;
  static function Obj get();
    ++calls;
    if (obj == null) obj = new;
    return obj;
  endfunction
  static function int index();
    ++indexes;
    return 1;
  endfunction
endclass

class User;
  function void discard();
    void'(Getter::get().y.rand_mode());
    void'(Getter::get().c.constraint_mode());
  endfunction
endclass

module t;
  User u;
  initial begin
    u = new;
    void'(Getter::get().y.rand_mode());
    `checkd(Getter::calls, 1);
    void'(Getter::get().c.constraint_mode());
    `checkd(Getter::calls, 2);
    /* verilator lint_off IGNOREDRETURN */
    Getter::get().y.rand_mode();
    Getter::get().c.constraint_mode();
    /* verilator lint_on IGNOREDRETURN */
    `checkd(Getter::calls, 4);
    u.discard();
    `checkd(Getter::calls, 6);
    // Of a variable of an object of an object, and of an element of an array of objects
    void'(Getter::get().h.v.rand_mode());
    `checkd(Getter::calls, 7);
    Getter::objs[1] = new;
    void'(Getter::objs[Getter::index()].y.rand_mode());
    `checkd(Getter::indexes, 1);
    void'(Getter::objs[Getter::index()].c.constraint_mode());
    `checkd(Getter::indexes, 2);
    // The modes are unchanged
    `checkd(Getter::get().y.rand_mode(), 1);
    `checkd(Getter::get().c.constraint_mode(), 1);
    `checkd(Getter::objs[1].y.rand_mode(), 1);
    `checkd(Getter::calls, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
