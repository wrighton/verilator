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

// Guards and short-circuit operators comparing the handles with null
class Guards;
  Cfg cfg, cfg2;
  rand bit g1, g2, g4, g5, e1, e2;
  rand bit [6:0] g3;
  constraint c1 {
    if (cfg != null && cfg.mode > 7'd63) g1 == 1'b1;
    else g1 == 1'b0;
  }
  constraint c2 {
    (cfg != null && cfg.mode > 7'd63) -> g2 == 1'b1;
    !(cfg != null && cfg.mode > 7'd63) -> g2 == 1'b0;
  }
  constraint c3 {g3 == (cfg != null ? cfg.mode : 7'd101);}
  constraint c4 {
    if (cfg == null || cfg2 == null || cfg.mode != cfg2.mode) g4 == 1'b0;
    else g4 == 1'b1;
  }
  constraint c5 {
    if (cfg != null && (cfg2 != null && cfg.mode > cfg2.mode)) g5 == 1'b1;
    else g5 == 1'b0;
  }
  constraint c6 {e1 == (cfg != null && cfg.mode > 7'd40);}
  constraint c7 {e2 == (cfg == null || cfg.mode < 7'd40);}
endclass

class GuardsSeq;
  rand Guards g;
  rand Cfg a, b;
  function new;
    a = new;
    b = new;
    g = new;
  endfunction
endclass

// Short-circuit operators whose own left operand or condition reads the object's member
class ExprReads;
  Cfg cfg;
  rand bit e3;
  rand bit [6:0] e4;
  constraint c {
    e3 == (cfg.mode > 7'd40 && cfg.mode < 7'd60);
    e4 == (cfg.mode > 7'd50 ? 7'd1 : 7'd2);
  }
endclass

class ExprSeq;
  rand ExprReads r;
  rand Cfg cfg;
  function new;
    cfg = new;
    r = new;
    r.cfg = cfg;
  endfunction
endclass

// A guard reading the object's member itself, and one with a random operand
class SelfGuard;
  Cfg cfg;
  rand bit m1, m2;
  rand bit [6:0] x;
  constraint c1 {
    if (cfg.mode > 7'd50 || cfg.mode < 7'd10) m1 == 1'b1;
    else m1 == 1'b0;
  }
  constraint c2 {
    if (x > 7'd20 && cfg.mode > 7'd30) m2 == 1'b1;
    else m2 == 1'b0;
  }
endclass

class SelfGuardSeq;
  rand SelfGuard s;
  rand Cfg cfg;
  function new;
    cfg = new;
    s = new;
    s.cfg = cfg;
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
      // Break the cycle of handles, which reference counting would not free
      o.a.peer = null;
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
    // Guards with both handles holding the holder's objects, one, or none
    begin
      GuardsSeq o;
      o = new;
      o.g.cfg = o.a;
      o.g.cfg2 = o.b;
      repeat (20) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.g.g1, o.a.mode > 7'd63);
        `checkd(o.g.g2, o.a.mode > 7'd63);
        `checkd(o.g.g3, o.a.mode);
        `checkd(o.g.g4, o.a.mode == o.b.mode);
        `checkd(o.g.g5, o.a.mode > o.b.mode);
        `checkd(o.g.e1, o.a.mode > 7'd40);
        `checkd(o.g.e2, o.a.mode < 7'd40);
      end
      o.g.cfg2 = null;
      repeat (10) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.g.g1, o.a.mode > 7'd63);
        `checkd(o.g.g3, o.a.mode);
        `checkd(o.g.g4, 1'b0);
        `checkd(o.g.g5, 1'b0);
      end
      o.g.cfg = null;
      repeat (10) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.g.g1, 1'b0);
        `checkd(o.g.g2, 1'b0);
        `checkd(o.g.g3, 7'd101);
        `checkd(o.g.g4, 1'b0);
        `checkd(o.g.g5, 1'b0);
        `checkd(o.g.e1, 1'b0);
        `checkd(o.g.e2, 1'b1);
      end
    end
    // Short-circuit operators reading the object's member on their left
    begin
      ExprSeq o;
      o = new;
      repeat (30) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.r.e3, o.cfg.mode > 7'd40 && o.cfg.mode < 7'd60);
        `checkd(o.r.e4, o.cfg.mode > 7'd50 ? 7'd1 : 7'd2);
      end
    end
    // Guards reading the object's member, alone and with a random operand
    begin
      SelfGuardSeq o;
      o = new;
      repeat (30) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.s.m1, o.cfg.mode > 7'd50 || o.cfg.mode < 7'd10);
        `checkd(o.s.m2, o.s.x > 7'd20 && o.cfg.mode > 7'd30);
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
