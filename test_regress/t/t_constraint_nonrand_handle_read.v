// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading a rand member through a non-rand class handle reads the random variable
// of an object the same randomize() randomizes through a rand class handle, so the constraint
// holds with its value; of another object, the member is a state variable

class Cfg;
  rand bit [6:0] mode;
  constraint c {mode < 7'd100;}
endclass

class Item;
  Cfg cfg;
  rand bit [6:0] m;
  constraint c {m == cfg.mode;}
endclass

// The item before the object it reads
class ItemFirst;
  rand Item it;
  rand Cfg cfg;
  function new;
    cfg = new;
    it = new;
    it.cfg = cfg;
  endfunction
endclass

// The object before the item
class CfgFirst;
  rand Cfg cfg;
  rand Item it;
  function new;
    cfg = new;
    it = new;
    it.cfg = cfg;
  endfunction
endclass

// Both selected by the holder's constraints
class Selected;
  rand Item it;
  rand Cfg cfg;
  constraint k {
    it.m < 7'd120;
    cfg.mode > 7'd2;
  }
  function new;
    cfg = new;
    it = new;
    it.cfg = cfg;
  endfunction
endclass

// The item's handle switches between two objects of the solve, and another object
class TwoCfgs;
  rand Item it;
  rand Cfg c1, c2;
  constraint k {c1.mode != c2.mode;}
  function new;
    c1 = new;
    c2 = new;
    it = new;
  endfunction
endclass

// A holder of a class derived from that of the item's handle
class CfgD extends Cfg;
  rand bit [6:0] extra;
  constraint cd {extra == mode + 7'd1;}
endclass

class DerivedHolder;
  rand Item it;
  rand CfgD cfg;
  function new;
    cfg = new;
    it = new;
    it.cfg = cfg;
  endfunction
endclass

// The holder's own constraint
class HolderRead;
  rand Cfg cfg;
  Cfg view;
  rand bit [6:0] y;
  constraint k {y == view.mode + 7'd1;}
  function new;
    cfg = new;
    view = cfg;
  endfunction
endclass

// A guard keeps a read through a null handle out
class Guarded;
  Cfg cfg;
  rand bit m;
  constraint c {
    if (cfg != null && cfg.mode > 7'd63) m == 1'b1;
    else m == 1'b0;
  }
endclass

class GuardSeq;
  rand Guarded g;
  rand Cfg cfg;
  function new;
    cfg = new;
    g = new;
  endfunction
endclass

// Objects reading each other, and a read in a set and in an index of a state array
class Node;
  rand bit [6:0] v;
  Node peer;
  bit [6:0] table_v[4] = '{7'd9, 7'd19, 7'd29, 7'd39};
  rand bit [6:0] w;
  constraint c {
    v != peer.v;
    w inside {peer.v, 7'd101};
  }
endclass

class Chain;
  rand Node a, b;
  rand bit [6:0] z;
  Node far;
  constraint k {z == a.table_v[far.v%4];}
  function new;
    a = new;
    b = new;
    far = new;
    a.peer = b;
    b.peer = a;
  endfunction
endclass

module t;
  int randomize_result;
  initial begin
    // The item reads the object of the holder's handle declared after it
    begin
      ItemFirst o;
      o = new;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, o.cfg.mode);
        `checkd(o.cfg.mode < 7'd100, 1'b1);
      end
    end
    // Declared before it
    begin
      CfgFirst o;
      o = new;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, o.cfg.mode);
      end
    end
    // Both handles selected by the holder's constraints, also with an inline constraint
    begin
      Selected o;
      o = new;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, o.cfg.mode);
        `checkd(o.cfg.mode > 7'd2 && o.cfg.mode < 7'd100, 1'b1);
        randomize_result = o.randomize() with {cfg.mode == 7'd55;};
        `checkd(randomize_result, 1);
        `checkd(o.it.m, 7'd55);
      end
    end
    // The holder's handle is of a class derived from that of the item's handle
    begin
      DerivedHolder o;
      o = new;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, o.cfg.mode);
        `checkd(o.cfg.extra, o.cfg.mode + 7'd1);
      end
    end
    // The holder's own constraint
    begin
      HolderRead o;
      o = new;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.y, o.cfg.mode + 7'd1);
      end
    end
    // Objects reading each other, in a set; a read in an index is of the value before the call
    begin
      Chain o;
      o = new;
      for (int i = 0; i < 20; ++i) begin
        o.far.v = 7'(i);
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.a.v != o.b.v, 1'b1);
        `checkd(o.a.w == o.b.v || o.a.w == 7'd101, 1'b1);
        `checkd(o.b.w == o.a.v || o.b.w == 7'd101, 1'b1);
        `checkd(o.z, o.a.table_v[i%4]);
        `checkd(o.far.v, 7'(i));
      end
    end
    // The item's handle holds one of two objects of the solve, or another object, whose member
    // is a state variable
    begin
      TwoCfgs o;
      Cfg other;
      bit [6:0] otherMode;
      o = new;
      other = new;
      for (int i = 0; i < 30; ++i) begin
        case (i % 3)
          0: o.it.cfg = o.c1;
          1: o.it.cfg = o.c2;
          default: begin
            o.it.cfg = other;
            other.mode = 7'(i * 3);
          end
        endcase
        otherMode = other.mode;
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, o.it.cfg.mode);
        `checkd(o.c1.mode != o.c2.mode, 1'b1);
        `checkd(other.mode, otherMode);
      end
    end
    // The item's handle holds another object than the holder's
    begin
      ItemFirst o;
      Cfg other;
      o = new;
      other = new;
      o.it.cfg = other;
      other.mode = 7'd112;
      repeat (5) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.it.m, 7'd112);
        `checkd(other.mode, 7'd112);
      end
    end
    // With a null handle, the guard keeps the read out
    begin
      GuardSeq o;
      o = new;
      repeat (10) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.g.m, 1'b0);
      end
    end
    // std::randomize() in a module reads the member as a state variable
    begin
      Cfg c;
      bit [6:0] x;
      c = new;
      c.mode = 7'd5;
      randomize_result = std::randomize(x) with {x == c.mode;};
      `checkd(randomize_result, 1);
      `checkd(x, 7'd5);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
