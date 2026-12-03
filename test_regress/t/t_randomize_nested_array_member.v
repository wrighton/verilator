// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of an object of a rand handle of the elements of a rand handle array, of one
// dimension, apply when a constraint of the class holding the array, directly or through member
// objects, reads the object's fields (IEEE 1800-2023 18.5.8)

typedef class Blk;

// Declared before the classes of the objects, whose clones of their member objects'
// constraints it reads
class Early3;
  rand Blk b;
  constraint c {foreach (b.r[i]) soft b.r[i].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

class Fld;
  rand bit [63:0] value;
  rand bit [7:0] other;
  int unsigned m_size;
  constraint valid_c {if (m_size < 64) value < (64'h1 << m_size);}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Rg;
  rand Fld f;
  function new();
    f = new(8);
  endfunction
endclass

class Blk;
  rand Rg r[4];
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

class BlkDyn;
  rand Rg r[];
  function new();
    r = new[4];
    foreach (r[i]) r[i] = new;
  endfunction
endclass

class BlkQueue;
  rand Rg r[$];
  function new();
    repeat (4) begin
      Rg rg = new;
      r.push_back(rg);
    end
  endfunction
endclass

class BlkAssoc;
  rand Rg r[int];
  function new();
    for (int k = 0; k < 4; ++k) r[k * 3] = new;
  endfunction
endclass

class Top;
  rand Blk b;
  function new();
    b = new;
  endfunction
endclass

// The array through a member object, its elements' member object read softly
class Soft3;
  rand Blk b;
  constraint c {foreach (b.r[i]) soft b.r[i].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

// Read by a hard constraint
class Hard3;
  rand Blk b;
  constraint c {foreach (b.r[i]) b.r[i].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

// Through two member objects
class Soft4;
  rand Top t;
  constraint c {foreach (t.b.r[i]) soft t.b.r[i].f.value > 3;}
  function new();
    t = new;
  endfunction
endclass

// Arrays of other kinds through a member object
class Dyn3;
  rand BlkDyn b;
  constraint c {foreach (b.r[i]) soft b.r[i].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

class Queue3;
  rand BlkQueue b;
  constraint c {foreach (b.r[i]) soft b.r[i].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

class Assoc3;
  rand BlkAssoc b;
  constraint c {foreach (b.r[k]) soft b.r[k].f.value > 3;}
  function new();
    b = new;
  endfunction
endclass

// An associative array of this class
class Assoc2;
  rand Rg r[string];
  constraint c {foreach (r[k]) soft r[k].f.value > 3;}
  function new();
    r["a"] = new;
    r["b"] = new;
  endfunction
endclass

// The array of this class
class Soft2;
  rand Rg r[4];
  constraint c {foreach (r[i]) soft r[i].f.value > 3;}
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

// Elements of the class of the object
class Soft1;
  rand Fld f[4];
  constraint c {foreach (f[i]) soft f[i].value > 3;}
  function new();
    foreach (f[i]) f[i] = new(8);
  endfunction
endclass

// Another field of the object read: the object's constraint reads the value only
class Other3;
  rand Blk b;
  constraint c {foreach (b.r[i]) b.r[i].f.other == 8'(i + 1);}
  function new();
    b = new;
  endfunction
endclass

// Not read: each object randomized by its own randomize()
class Plain3;
  rand Blk b;
  function new();
    b = new;
  endfunction
endclass

// With the constraint of one element's object off (IEEE 1800-2023 18.9), which pinning the
// element's value to 300 conflicts with
class ModeNested;
  rand Blk b;
  bit pin;
  constraint c {if (pin) b.r[1].f.value == 300;}
  function new();
    b = new;
  endfunction
endclass

class ModeTop2;
  rand Rg r[4];
  bit pin;
  constraint c {if (pin) r[1].f.value == 300;}
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

class ModeTop1;
  rand Fld f[4];
  bit pin;
  constraint c {if (pin) f[1].value == 300;}
  function new();
    foreach (f[i]) f[i] = new(8);
  endfunction
endclass

module t;
  initial begin
    automatic Soft3 s3 = new;
    automatic Hard3 h3 = new;
    automatic Soft4 s4 = new;
    automatic Soft2 s2 = new;
    automatic Soft1 s1 = new;
    automatic Other3 o3 = new;
    automatic Plain3 p3 = new;
    automatic Dyn3 d3 = new;
    automatic Queue3 q3 = new;
    automatic Assoc3 a3 = new;
    automatic Assoc2 a2 = new;
    automatic Early3 e3 = new;
    automatic ModeNested mn = new;
    automatic ModeTop2 m2 = new;
    automatic ModeTop1 m1 = new;
    int res;
    repeat (10) begin
      res = s3.randomize();
      `checkd(res, 1);
      res = h3.randomize();
      `checkd(res, 1);
      res = s4.randomize();
      `checkd(res, 1);
      res = s2.randomize();
      `checkd(res, 1);
      res = s1.randomize();
      `checkd(res, 1);
      res = o3.randomize();
      `checkd(res, 1);
      res = p3.randomize();
      `checkd(res, 1);
      res = d3.randomize();
      `checkd(res, 1);
      res = q3.randomize();
      `checkd(res, 1);
      res = a3.randomize();
      `checkd(res, 1);
      res = a2.randomize();
      `checkd(res, 1);
      res = e3.randomize();
      `checkd(res, 1);
      for (int i = 0; i < 4; ++i) begin
        `checkd(s3.b.r[i].f.value < 256, 1'b1);
        `checkd(s3.b.r[i].f.value > 3, 1'b1);
        `checkd(h3.b.r[i].f.value < 256, 1'b1);
        `checkd(h3.b.r[i].f.value > 3, 1'b1);
        `checkd(s4.t.b.r[i].f.value < 256, 1'b1);
        `checkd(s4.t.b.r[i].f.value > 3, 1'b1);
        `checkd(s2.r[i].f.value < 256, 1'b1);
        `checkd(s2.r[i].f.value > 3, 1'b1);
        `checkd(s1.f[i].value < 256, 1'b1);
        `checkd(s1.f[i].value > 3, 1'b1);
        `checkd(o3.b.r[i].f.value < 256, 1'b1);
        `checkd(o3.b.r[i].f.other, 8'(i + 1));
        `checkd(p3.b.r[i].f.value < 256, 1'b1);
        `checkd(d3.b.r[i].f.value < 256, 1'b1);
        `checkd(d3.b.r[i].f.value > 3, 1'b1);
        `checkd(q3.b.r[i].f.value < 256, 1'b1);
        `checkd(q3.b.r[i].f.value > 3, 1'b1);
        `checkd(a3.b.r[i * 3].f.value < 256, 1'b1);
        `checkd(a3.b.r[i * 3].f.value > 3, 1'b1);
        `checkd(e3.b.r[i].f.value < 256, 1'b1);
        `checkd(e3.b.r[i].f.value > 3, 1'b1);
      end
      foreach (a2.r[k]) begin
        `checkd(a2.r[k].f.value < 256, 1'b1);
        `checkd(a2.r[k].f.value > 3, 1'b1);
      end
    end
    // Off in one element's object: that object is free, the others still constrained
    mn.b.r[1].f.valid_c.constraint_mode(0);
    m2.r[1].f.valid_c.constraint_mode(0);
    m1.f[1].valid_c.constraint_mode(0);
    mn.pin = 1;
    m2.pin = 1;
    m1.pin = 1;
    repeat (5) begin
      res = mn.randomize();
      `checkd(res, 1);
      res = m2.randomize();
      `checkd(res, 1);
      res = m1.randomize();
      `checkd(res, 1);
      `checkd(mn.b.r[1].f.value, 300);
      `checkd(m2.r[1].f.value, 300);
      `checkd(m1.f[1].value, 300);
      `checkd(mn.b.r[2].f.value < 256, 1'b1);
      `checkd(m2.r[2].f.value < 256, 1'b1);
      `checkd(m1.f[2].value < 256, 1'b1);
    end
    // On again: the pin conflicts with it
    mn.b.r[1].f.valid_c.constraint_mode(1);
    m2.r[1].f.valid_c.constraint_mode(1);
    m1.f[1].valid_c.constraint_mode(1);
    res = mn.randomize();
    `checkd(res, 0);
    res = m2.randomize();
    `checkd(res, 0);
    res = m1.randomize();
    `checkd(res, 0);
    mn.pin = 0;
    m2.pin = 0;
    m1.pin = 0;
    res = mn.randomize();
    `checkd(res, 1);
    res = m2.randomize();
    `checkd(res, 1);
    res = m1.randomize();
    `checkd(res, 1);
    `checkd(mn.b.r[1].f.value < 256, 1'b1);
    `checkd(m2.r[1].f.value < 256, 1'b1);
    `checkd(m1.f[1].value < 256, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
