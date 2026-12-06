// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading a member through a class handle in a rand unpacked struct is not
// solved with the object holding the struct yet where the handle is in an array, where the
// handle's class holds rand class handles, or where a class derived from it declares
// constraints, so randomize() fails with a warning naming the read, leaving every variable
// unchanged (IEEE 1800-2023 18.6.3); once solved, each call here returns 1.

class Obj;
  rand bit [3:0] x;
endclass

typedef struct {
  rand Obj h;
  rand bit [3:0] y;
} st_t;

class ArrayHolder;
  rand st_t sa[2];
  constraint c_sa {sa[1].h.x > 4'd2;}
endclass

class EachHolder;
  rand st_t sa[2];
  constraint c_sa {foreach (sa[i]) sa[i].h.x > 4'd2;}
endclass

// Of an object holding a rand class handle
class Outer;
  rand Obj o;
  rand bit [3:0] x;
  function new;
    o = new;
  endfunction
endclass

typedef struct {rand Outer h;} outer_t;

class OuterHolder;
  rand outer_t s;
  rand bit [3:0] k;
  constraint c {s.h.x == k;}
endclass

// Of a handle whose object is of a derived class overriding a constraint (IEEE 1800-2023
// 18.5.2)
class Base;
  rand bit [3:0] x;
  constraint c {x == 4'd1;}
endclass

class Derived extends Base;
  constraint c {x == 4'd2;}
endclass

typedef struct {rand Base h;} base_t;

class DerivedHolder;
  rand base_t s;
  rand bit [3:0] k;
  constraint c {k == s.h.x;}
  function new;
    Derived d = new;
    s.h = d;
  endfunction
endclass

// Also refused where the derived class adds a constrained dynamic array
class SizedBase;
  rand bit [3:0] x;
  constraint c {x == 4'd1;}
endclass

class SizedDerived extends SizedBase;
  rand bit a[];
  constraint c {x == 4'd2;}
  constraint c_a {a.size() == 1;}
endclass

typedef struct {rand SizedBase h;} sized_t;

class SizedHolder;
  rand sized_t s;
  rand bit [3:0] k;
  constraint c {k == s.h.x;}
  function new;
    SizedDerived d = new;
    s.h = d;
  endfunction
endclass

// The same object through a plain rand handle is solved with its own class's constraints
class PlainDerivedHolder;
  rand Base h;
  rand bit [3:0] k;
  constraint c {k == h.x;}
  function new;
    Derived d = new;
    h = d;
  endfunction
endclass

module t;
  initial begin
    automatic ArrayHolder ah = new;
    automatic EachHolder eh = new;
    automatic OuterHolder oh = new;
    int ok;
    ah.sa[1].h = new;
    ah.sa[1].h.x = 4'd1;
    ah.sa[0].y = 4'd6;
    ok = ah.randomize();
    `checkd(ok, 0);
    `checkd(ah.sa[1].h.x, 1);
    `checkd(ah.sa[0].y, 6);
    eh.sa[0].h = new;
    eh.sa[1].h = new;
    eh.sa[0].h.x = 4'd1;
    eh.sa[1].h.x = 4'd2;
    ok = eh.randomize();
    `checkd(ok, 0);
    `checkd(eh.sa[0].h.x, 1);
    `checkd(eh.sa[1].h.x, 2);
    oh.s.h = new;
    oh.s.h.x = 4'd3;
    oh.k = 4'd8;
    ok = oh.randomize();
    `checkd(ok, 0);
    `checkd(oh.s.h.x, 3);
    `checkd(oh.k, 8);
    begin
      automatic DerivedHolder dh = new;
      automatic PlainDerivedHolder ph = new;
      automatic SizedHolder zh = new;
      dh.s.h.x = 4'd5;
      dh.k = 4'd6;
      ok = dh.randomize();
      `checkd(ok, 0);
      `checkd(dh.s.h.x, 5);
      `checkd(dh.k, 6);
      zh.s.h.x = 4'd5;
      zh.k = 4'd6;
      ok = zh.randomize();
      `checkd(ok, 0);
      `checkd(zh.s.h.x, 5);
      `checkd(zh.k, 6);
      repeat (3) begin
        ok = ph.randomize();
        `checkd(ok, 1);
        `checkd(ph.h.x, 2);
        `checkd(ph.k, 2);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
