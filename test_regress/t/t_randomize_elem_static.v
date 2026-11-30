// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Static rand members of the objects of a rand handle array are one variable for all of them

class Elem;
  rand static bit [6:0] s;
  rand static bit [6:0] t;
  rand bit [6:0] w;
  constraint ec {
    s < 7'd32;
    w < 7'd48;
  }
endclass

class Holder;
  rand Elem a[2];
  constraint hc {foreach (a[i]) a[i].w == a[i].s;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Of no object: not randomized; randc: cyclic, once in a call for several arrays
class CElem;
  randc static bit [3:0] c;
  rand bit [3:0] v;
endclass

class CHolder;
  rand CElem none[];
  rand CElem a[2];
  rand CElem b[1];
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// Statics of the same name of two classes, and named as a variable of the holder: others
class G1;
  rand bit [7:0] v;
  static rand bit [7:0] u;
  static rand bit [7:0] s;
  constraint c_s {s < 8'd10;}
endclass

class G2;
  rand bit [7:0] v;
  static rand bit [7:0] u;
  static rand bit [7:0] s;
  constraint c_s {s > 8'd200;}
endclass

class GHolder;
  rand G1 a[2];
  rand G2 b[2];
  rand bit [7:0] u;
  constraint c {
    foreach (a[i]) a[i].v < 8'd100;
    foreach (b[i]) b[i].v < 8'd100;
    u > 8'd250;
  }
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

class EmptyHolder;
  rand Elem none[];
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic CHolder ch = new;
    automatic EmptyHolder eh = new;
    automatic GHolder gh = new;
    int u1_changes;
    int u2_changes;
    bit [7:0] last_u1;
    bit [7:0] last_u2;
    bit [15:0] seen;
    int randomize_result;
    int s_changes;
    int t_changes;
    bit [6:0] last_s;
    bit [6:0] last_t;

    // Read by constraints: solved as one variable
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(Elem::s < 32, 1);
      `checkd(h.a[0].w, Elem::s);
      `checkd(h.a[1].w, Elem::s);
      if (Elem::s != last_s) ++s_changes;
      if (Elem::t != last_t) ++t_changes;
      last_s = Elem::s;
      last_t = Elem::t;
    end
    `checkd(s_changes > 10, 1);
    // Read by none: randomized
    `checkd(t_changes > 10, 1);

    // Its rand_mode off, through any of the objects: kept, with the solve reading it
    h.a[0].s = 7'd5;
    h.a[0].s.rand_mode(0);
    h.a[1].t.rand_mode(0);
    last_t = Elem::t;
    randomize_result = h.randomize();
    `checkd(randomize_result, 1);
    `checkd(Elem::s, 5);
    `checkd(h.a[0].w, 5);
    `checkd(h.a[1].w, 5);
    `checkd(Elem::t, last_t);
    h.a[0].s = 7'd99;
    randomize_result = h.randomize();
    `checkd(randomize_result, 0);
    `checkd(Elem::s, 99);
    `checkd(h.a[0].w, 5);

    h.a[1].s.rand_mode(1);
    randomize_result = h.randomize();
    `checkd(randomize_result, 1);
    `checkd(Elem::s < 32, 1);
    `checkd(h.a[0].w, Elem::s);
    `checkd(h.a[1].w, Elem::s);

    Elem::t = 7'd9;
    h.a[1].t.rand_mode(1);
    repeat (8) begin
      randomize_result = eh.randomize();
      `checkd(randomize_result, 1);
      `checkd(Elem::t, 9);
    end

    repeat (2) begin
      seen = 0;
      repeat (16) begin
        randomize_result = ch.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen[CElem::c], 0);
        seen[CElem::c] = 1;
      end
    end

    repeat (20) begin
      randomize_result = gh.randomize();
      `checkd(randomize_result, 1);
      `checkd(gh.u > 250, 1);
      `checkd(G1::s < 10, 1);
      `checkd(G2::s > 200, 1);
      if (G1::u != last_u1) ++u1_changes;
      if (G2::u != last_u2) ++u2_changes;
      last_u1 = G1::u;
      last_u2 = G2::u;
    end
    `checkd(u1_changes > 10, 1);
    `checkd(u2_changes > 10, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
