// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object reached through a rand handle of rand_mode off, and through one on, is randomized
// through the latter (IEEE 1800-2023 18.8): its constraints there hold, also when the objects
// holding both handles are solved with the object randomized, whichever handle comes first.
// The constraints read through the handle of rand_mode off hold whatever they read there.

class Leaf;
  rand bit [7:0] x;
endclass

// Merged into the solve of the object holding it, as of a derived class
class Pair;
  rand Leaf held, live;
  rand bit tag;
  constraint c {
    held.x > 8'd100 -> tag == 1;
    live.x == 8'd32;
  }
endclass

class DerivedPair extends Pair;
  constraint d {tag == 1;}
endclass

class PairHolder;
  rand Pair p;
  constraint c {p.tag == 1;}
endclass

// The same, the handle of rand_mode on first
class RevPair;
  rand Leaf alive, held;
  rand bit tag;
  constraint c {
    held.x > 8'd100 -> tag == 1;
    alive.x == 8'd32;
  }
endclass

class DerivedRevPair extends RevPair;
  constraint d {tag == 1;}
endclass

class RevPairHolder;
  rand RevPair p;
  constraint c {p.tag == 1;}
endclass

// Each handle held by another object, both merged
class Side;
  rand Leaf l;
  rand bit tag;
endclass

class FrozenSide extends Side;
  constraint d {
    l.x > 8'd100 -> tag == 1;
    tag == 1;
  }
endclass

class LiveSide extends Side;
  constraint d {
    l.x == 8'd32;
    tag == 1;
  }
endclass

class SideHolder;
  rand Side a, b;
  constraint c {
    a.tag == 1;
    b.tag == 1;
  }
endclass

module t;
  initial begin
    PairHolder ph;
    DerivedPair dp;
    RevPairHolder rh;
    DerivedRevPair rp;
    SideHolder sh;
    FrozenSide fs;
    LiveSide ls;
    Leaf leaf;
    int randomize_result;

    ph = new;
    dp = new;
    ph.p = dp;
    dp.live = new;
    dp.held = dp.live;
    dp.held.rand_mode(0);
    rh = new;
    rp = new;
    rh.p = rp;
    rp.alive = new;
    rp.held = rp.alive;
    rp.held.rand_mode(0);
    repeat (5) begin
      dp.live.x = 1;
      randomize_result = ph.randomize();
      `checkd(randomize_result, 1);
      `checkd(dp.live.x, 32);
      rp.alive.x = 1;
      randomize_result = rh.randomize();
      `checkd(randomize_result, 1);
      `checkd(rp.alive.x, 32);
    end

    // Either side first
    sh = new;
    fs = new;
    ls = new;
    leaf = new;
    fs.l = leaf;
    ls.l = leaf;
    fs.l.rand_mode(0);
    repeat (2) begin
      sh.a = fs;
      sh.b = ls;
      leaf.x = 1;
      randomize_result = sh.randomize();
      `checkd(randomize_result, 1);
      `checkd(leaf.x, 32);
      sh.a = ls;
      sh.b = fs;
      leaf.x = 1;
      randomize_result = sh.randomize();
      `checkd(randomize_result, 1);
      `checkd(leaf.x, 32);
    end

    // Through the handle of rand_mode off alone, it keeps its value
    dp.live = new;
    dp.live.x = 7;
    dp.held.x = 2;
    randomize_result = ph.randomize();
    `checkd(randomize_result, 1);
    `checkd(dp.held.x, 2);
    `checkd(dp.live.x, 32);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
