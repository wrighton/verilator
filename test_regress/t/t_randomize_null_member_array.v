// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The object of a null rand class handle is not randomized, so the constraints of its class on
// elements of its array members do not apply (IEEE 1800-2023 18.4): the holder's randomize()
// succeeds. Through a non-null handle they hold. A constraint of the holder itself reading an
// element through the null handle fails randomize() (18.5.12).

class Elems;
  rand bit [1:0] arr[3];
  rand bit [1:0] p, q;
  constraint c_e {
    arr[0] < 2;
    arr[2] != arr[1];
    unique {p, q, arr[0]};
  }
endclass

class Holder;
  rand Elems e;
  rand int x;
  constraint c_x {x inside {[0 : 9]};}
endclass

class Outer;
  rand Holder holder;
endclass

class Reader;
  rand Elems e;
  rand bit [1:0] y;
  constraint c_r {y == e.arr[1];}
endclass

module t;
  initial begin
    Holder h;
    Outer o;
    Reader r;
    int ok;
    h = new;
    repeat (8) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.x inside {[0 : 9]}, 1);
    end
    h.e = new;
    repeat (16) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.e.arr[0] < 2, 1);
      `checkd(h.e.arr[2] != h.e.arr[1], 1);
      `checkd(h.e.p != h.e.q && h.e.p != h.e.arr[0] && h.e.q != h.e.arr[0], 1);
    end
    // Two handles down
    o = new;
    o.holder = new;
    repeat (8) begin
      ok = o.randomize();
      `checkd(ok, 1);
    end
    o.holder.e = new;
    repeat (8) begin
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(o.holder.e.arr[0] < 2, 1);
    end
    // The holder's own read through the null handle
    r = new;
    ok = r.randomize();
    `checkd(ok, 0);
    r.e = new;
    repeat (8) begin
      ok = r.randomize();
      `checkd(ok, 1);
      `checkd(r.y, r.e.arr[1]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
