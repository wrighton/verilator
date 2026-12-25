// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A method writing a variable of the module under its own name, read through an argument passed
// by reference that refers to it, reads the value written

interface ifc;
  int x;
endinterface

module t;
  typedef struct {
    int x;
    int y;
  } st_t;

  int g;
  int arr[4];
  st_t s;
  int readFirst;
  int readLast;
  ifc i ();

  class V;
    virtual ifc h;
    function new(virtual ifc vi);
      h = vi;
    endfunction
    function void viaHandle();
      readFirst = h.x;
      t.i.x = 7;
      readLast = h.x;
    endfunction
    function void byName();
      readFirst = t.i.x;
      h.x = 9;
      readLast = t.i.x;
    endfunction
  endclass

  class C;
    static function void constRef(const ref int a);
      readFirst = a;
      g = 7;
      readLast = a;
    endfunction
    static function void readWrite(ref int a);
      readFirst = a;
      g = 8;
      readLast = a;
    endfunction
    function void method(const ref int a);
      readFirst = a;
      g = 9;
      readLast = a;
    endfunction
    static function void element(ref int a);
      readFirst = a;
      arr[2] = 7;
      readLast = a;
    endfunction
    static function void member(const ref st_t a);
      readFirst = a.y;
      s.y = 7;
      readLast = a.y;
    endfunction
    static function void passOn(const ref int a);
      constRef(a);
    endfunction
  endclass

  initial begin
    automatic C c = new;
    g = 3;
    C::constRef(g);
    `checkd(readFirst, 3);
    `checkd(readLast, 7);
    g = 3;
    C::readWrite(g);
    `checkd(readFirst, 3);
    `checkd(readLast, 8);
    g = 3;
    c.method(g);
    `checkd(readFirst, 3);
    `checkd(readLast, 9);
    arr = '{0, 0, 3, 0};
    C::element(arr[2]);
    `checkd(readFirst, 3);
    `checkd(readLast, 7);
    s = '{0, 3};
    C::member(s);
    `checkd(readFirst, 3);
    `checkd(readLast, 7);
    g = 3;
    C::passOn(g);
    `checkd(readFirst, 3);
    `checkd(readLast, 7);
    begin
      automatic V v = new(i);
      i.x = 3;
      v.viaHandle();
      `checkd(readFirst, 3);
      `checkd(readLast, 7);
      v.byName();
      `checkd(readFirst, 7);
      `checkd(readLast, 9);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
