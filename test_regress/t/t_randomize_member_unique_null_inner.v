// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A unique constraint of an object reading an array through a null member handle of that
// object is an evaluation error, so randomize() returns 0 (IEEE 1800-2023 18.5.12), also where
// a holder's constraint over the object's members takes in the object's constraints. Through a
// null handle to the object itself, the object is not randomized, so its constraints do not
// apply (18.4).

class Inner;
  rand bit [3:0] arr[3];
  rand bit [3:0] v;
endclass

class Obj;
  rand Inner c;
  rand bit [3:0] w;
  constraint c_u {
    unique {c.arr, w};
    w < 4;
  }
endclass

class ObjVar;
  rand Inner c;
  rand bit [3:0] w;
  constraint c_u {unique {c.arr, c.v, w};}
endclass

class Holder;
  rand Obj b;
  rand ObjVar bv;
  rand bit [3:0] x;
endclass

// Constrains the holder's members, so takes in the constraints of the objects below it
class Top;
  rand Holder h;
  constraint c_t {h.x > 0;}
endclass

class Deep;
  rand Top t;
  constraint c_d {t.h.x > 1;}
endclass

module t;
  initial begin
    Obj alone;
    Top top;
    Deep deep;
    int ok;
    alone = new;
    ok = alone.randomize();
    `checkd(ok, 0);
    top = new;
    top.h = new;
    // Null handles to the objects: not randomized
    repeat (4) begin
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.h.x > 0, 1);
    end
    // A null member of a non-null object
    top.h.b = new;
    ok = top.randomize();
    `checkd(ok, 0);
    top.h.b.c = new;
    top.h.bv = new;
    ok = top.randomize();
    `checkd(ok, 0);
    top.h.bv.c = new;
    repeat (16) begin
      ok = top.randomize();
      `checkd(ok, 1);
      foreach (top.h.b.c.arr[i]) begin
        `checkd(top.h.b.c.arr[i] != top.h.b.w, 1);
        `checkd(top.h.bv.c.arr[i] != top.h.bv.w && top.h.bv.c.arr[i] != top.h.bv.c.v, 1);
        foreach (top.h.b.c.arr[j]) if (i < j) `checkd(top.h.b.c.arr[i] != top.h.b.c.arr[j], 1);
      end
      `checkd(top.h.bv.c.v != top.h.bv.w, 1);
    end
    // Two handles down to the object
    deep = new;
    deep.t = new;
    deep.t.h = new;
    ok = deep.randomize();
    `checkd(ok, 1);
    deep.t.h.b = new;
    ok = deep.randomize();
    `checkd(ok, 0);
    deep.t.h.b.c = new;
    repeat (8) begin
      ok = deep.randomize();
      `checkd(ok, 1);
      foreach (deep.t.h.b.c.arr[i]) `checkd(deep.t.h.b.c.arr[i] != deep.t.h.b.w, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
