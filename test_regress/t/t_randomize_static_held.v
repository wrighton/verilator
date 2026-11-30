// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A rand static member read by the constraints of several held objects, each bounding it by
// its own state, is one variable: the holder's randomize() satisfies all the bounds at once,
// and fails, keeping the values, when they cannot all hold (IEEE 1800-2023 18.4, 18.6.3)

class Elem;
  static rand bit [3:0] s;
  rand bit [3:0] r;
  bit [3:0] lo;
  bit [3:0] hi;
  constraint c_s {
    s >= lo;
    s <= hi;
    r == s;
  }
endclass

class Holder #(int N = 3);
  rand Elem a[N];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class ConHolder;
  rand Elem a[2];
  rand bit [3:0] k;
  constraint c_k {k < 4'd8;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Held by separate handles, of a class also randomized alone
class PairHolder;
  rand Elem x;
  rand Elem y;
  function new;
    x = new;
    y = new;
  endfunction
endclass

// Reading no rand static: the member object of the member object of a held object, of a class
// also randomized alone, is solved by its own constraints
class Leaf;
  rand bit [3:0] w;
  constraint c_w {w < 4'd4;}
endclass

class Mid;
  rand Leaf n;
  rand bit [3:0] y;
  constraint c_y {y > 4'd10;}
  function new;
    n = new;
  endfunction
endclass

class Owner;
  rand Mid m;
  rand bit [3:0] x;
  function new;
    m = new;
  endfunction
endclass

class OwnerHolder;
  rand Owner e[2];
  constraint c_x {foreach (e[i]) e[i].x == 4'd5;}
  function new;
    foreach (e[i]) e[i] = new;
  endfunction
endclass

module t;
  task automatic bounds(Elem e, bit [3:0] lo, bit [3:0] hi);
    e.lo = lo;
    e.hi = hi;
  endtask

  initial begin
    automatic Holder #(3) h3 = new;
    automatic Holder #(1) h1 = new;
    automatic ConHolder hc = new;
    automatic PairHolder hp = new;
    automatic Elem alone = new;
    automatic Leaf leaf = new;
    automatic OwnerHolder ho = new;
    int ok;
    int seen;

    // Alone, by its own bounds
    bounds(alone, 4'd3, 4'd3);
    ok = alone.randomize();
    `checkd(ok, 1);
    `checkd(Elem::s, 3);

    // Of three objects: within all the bounds
    bounds(h3.a[0], 4'd0, 4'd15);
    bounds(h3.a[1], 4'd2, 4'd9);
    bounds(h3.a[2], 4'd4, 4'd6);
    seen = 0;
    repeat (24) begin
      ok = h3.randomize();
      `checkd(ok, 1);
      `checkd(Elem::s >= 4 && Elem::s <= 6, 1);
      foreach (h3.a[i]) `checkd(h3.a[i].r, Elem::s);
      seen |= 1 << (Elem::s - 4);
    end
    `checkd(seen, 7);

    // Bounds that cannot all hold: fails, and keeps the values
    bounds(h3.a[2], 4'd12, 4'd14);
    Elem::s = 4'd5;
    foreach (h3.a[i]) h3.a[i].r = 4'd7;
    repeat (4) begin
      ok = h3.randomize();
      `checkd(ok, 0);
      `checkd(Elem::s, 5);
      foreach (h3.a[i]) `checkd(h3.a[i].r, 7);
    end

    // Of one object
    bounds(h1.a[0], 4'd10, 4'd11);
    repeat (8) begin
      ok = h1.randomize();
      `checkd(ok, 1);
      `checkd(Elem::s >= 10 && Elem::s <= 11, 1);
    end

    // With constraints of the holder too
    bounds(hc.a[0], 4'd1, 4'd8);
    bounds(hc.a[1], 4'd8, 4'd15);
    repeat (8) begin
      ok = hc.randomize();
      `checkd(ok, 1);
      `checkd(Elem::s, 8);
      `checkd(hc.k < 8, 1);
    end
    bounds(hc.a[1], 4'd9, 4'd15);
    ok = hc.randomize();
    `checkd(ok, 0);
    `checkd(Elem::s, 8);

    // Through separate handles
    bounds(hp.x, 4'd0, 4'd2);
    bounds(hp.y, 4'd2, 4'd15);
    repeat (8) begin
      ok = hp.randomize();
      `checkd(ok, 1);
      `checkd(Elem::s, 2);
    end
    bounds(hp.y, 4'd3, 4'd15);
    ok = hp.randomize();
    `checkd(ok, 0);
    `checkd(Elem::s, 2);

    // Of a class reading no rand static
    repeat (8) begin
      ok = leaf.randomize();
      `checkd(ok, 1);
      `checkd(leaf.w < 4, 1);
      ok = ho.randomize();
      `checkd(ok, 1);
      foreach (ho.e[i]) begin
        `checkd(ho.e[i].x, 5);
        `checkd(ho.e[i].m.y > 10, 1);
        `checkd(ho.e[i].m.n.w < 4, 1);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
