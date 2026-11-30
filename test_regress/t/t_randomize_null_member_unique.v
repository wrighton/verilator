// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The object of a null rand class handle is not randomized, so its constraints, a unique
// constraint too, do not apply (IEEE 1800-2023 18.4, 18.5.4): the holder's randomize()
// succeeds. Through a non-null handle the unique constraint holds.

class Two;
  rand bit [1:0] p, q, r;
  constraint c_u {
    unique {p, q};
    p inside {[0 : 1]};
    q inside {[0 : 1]};
  }
endclass

class Three;
  rand bit [1:0] p, q, r;
  constraint c_u {unique {p, q, r};}
endclass

class Holder;
  rand Two two;
  rand Three three;
  rand int x;
  constraint c_x {x inside {[0 : 9]};}
endclass

class Outer;
  rand Holder holder;
  rand int y;
  constraint c_y {y inside {[0 : 9]};}
endclass

// A unique constraint of the holder over members of two objects
class Mixed;
  rand Two a;
  rand Two b;
  constraint c_m {unique {a.r, b.r};}
endclass

module t;
  initial begin
    Holder h;
    Outer o;
    Mixed m;
    Two alone;
    int ok;
    h = new;
    // Both handles null
    repeat (8) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.x inside {[0 : 9]}, 1);
    end
    // One null, one not
    h.two = new;
    repeat (16) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.two.p != h.two.q, 1);
    end
    h.two = null;
    h.three = new;
    repeat (16) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.three.p != h.three.q && h.three.p != h.three.r && h.three.q != h.three.r, 1);
    end
    // A null handle two levels down, and its class also randomized alone
    o = new;
    alone = new;
    repeat (8) begin
      ok = o.randomize();
      `checkd(ok, 1);
      ok = alone.randomize();
      `checkd(ok, 1);
      `checkd(alone.p != alone.q, 1);
    end
    o.holder = new;
    repeat (8) begin
      ok = o.randomize();
      `checkd(ok, 1);
    end
    o.holder.two = new;
    repeat (16) begin
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(o.holder.two.p != o.holder.two.q, 1);
    end
    // The holder's own unique over two non-null objects
    m = new;
    m.a = new;
    m.b = new;
    repeat (16) begin
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(m.a.r != m.b.r, 1);
      `checkd(m.a.p != m.a.q && m.b.p != m.b.q, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
