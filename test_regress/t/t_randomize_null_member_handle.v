// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The object of a null rand class handle is not randomized, so its constraints do not apply
// (IEEE 1800-2023 18.4); those of a handle that is not null do

class Item;
  rand bit [3:0] v;
  bit [3:0] lim = 4'd5;
  rand bit [3:0] a;
  constraint c_v {v < lim;}
  constraint c_a {a > v;}
  constraint c_order {solve v before a;}
endclass

// Reading a rand static member
class Shared;
  static rand bit [3:0] s;
  bit [3:0] lo = 4'd9;
  constraint c_s {s > lo;}
endclass

// Also randomized on its own
class SharedAlone;
  static rand bit [3:0] s;
  bit [3:0] lo = 4'd9;
  constraint c_s {s > lo;}
endclass

class Leaf;
  rand bit [3:0] w;
  constraint c_w {w inside {[4'd2 : 4'd3]};}
endclass

class Mid;
  rand Leaf n;
  rand bit [3:0] y;
  constraint c_y {y < 4'd8;}
endclass

class Holder;
  rand Item h;
  rand Shared sh;
  rand SharedAlone sa;
  rand Mid m;
  rand bit [3:0] k;
  constraint c_k {k < 4'd5;}
  constraint c_g {
    if (h != null) k == h.v;
  }
endclass

module t;
  initial begin
    automatic Holder hd = new;
    automatic SharedAlone alone = new;
    int ok;

    ok = alone.randomize();
    `checkd(ok, 1);
    `checkd(SharedAlone::s > 9, 1);

    // All null
    repeat (4) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.k < 5, 1);
    end

    // Not null: their constraints apply
    hd.h = new;
    hd.sh = new;
    hd.sa = alone;
    hd.m = new;
    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.h.v < 5, 1);
      `checkd(hd.h.a > hd.h.v, 1);
      `checkd(hd.k, hd.h.v);
      `checkd(Shared::s > 9, 1);
      `checkd(SharedAlone::s > 9, 1);
      `checkd(hd.m.y < 8, 1);
    end

    // A null handle below one that is not
    repeat (4) begin
      ok = hd.randomize();
      `checkd(ok, 1);
    end
    hd.m.n = new;
    repeat (4) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.m.n.w inside {[2 : 3]}, 1);
    end

    // Null again
    hd.h = null;
    hd.sh = null;
    hd.sa = null;
    hd.m = null;
    repeat (4) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.k < 5, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
