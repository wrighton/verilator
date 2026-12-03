// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of the member objects of the objects of arrays of class handles of a member
// object of the class randomized are solved with its constraints (IEEE 1800-2023 18.5.9), as
// those of a scalar member are: every field stays within its own bound. The classes of the
// elements are each a different class derived from one base, another class derived from which
// constrains the size of an array, and the class randomized and the class of its member object
// are declared before the classes of the elements, as in a register model

class Obj;
  int id;
endclass

typedef class RegA;
typedef class RegB;
typedef class RegC;

class BlockBase extends Obj;
endclass

class Block extends BlockBase;
  rand RegA a[4];
  rand RegB b[3];
  rand RegC c[2];
  rand RegA one;
  function void build();
    foreach (a[i]) begin
      a[i] = new;
      a[i].build();
    end
    foreach (b[i]) begin
      b[i] = new;
      b[i].build();
    end
    foreach (c[i]) begin
      c[i] = new;
      c[i].build();
    end
    one = new;
    one.build();
  endfunction
endclass

class HolderBase extends Obj;
endclass

class Holder extends HolderBase;
  rand Block blk;
  constraint c_a {foreach (blk.a[i]) soft blk.a[i].f.value > 3;}
  constraint c_b {
    foreach (blk.b[i]) {
      blk.b[i].f.value != 1;
      soft blk.b[i].f.value == blk.a[i].f.value;
    }
  }
  constraint c_c {foreach (blk.c[i]) blk.c[i].f.value >= blk.c[i].g.value;}
  constraint c_one {soft blk.one.f.value > 3;}
  function new();
    blk = new;
    blk.build();
  endfunction
endclass

class Fld extends Obj;
  rand bit [63:0] value;
  local int unsigned m_size;
  constraint valid_c {if (64 > m_size) value < (64'h1 << m_size);}
  function void configure(int unsigned size);
    m_size = size;
  endfunction
  function int unsigned size();
    return m_size;
  endfunction
endclass

class RegBase extends Obj;
endclass

// Never made; its constraint on the size of an array leaves the fields of the other classes
// derived from the base bounded all the same
class RegQueue extends RegBase;
  rand bit [7:0] q[$];
  constraint c_size {q.size() <= 4;}
endclass

class RegA extends RegBase;
  rand Fld f;
  function void build();
    f = new;
    f.configure(8);
  endfunction
endclass

class RegB extends RegBase;
  rand Fld f;
  function void build();
    f = new;
    f.configure(6);
  endfunction
endclass

class RegC extends RegBase;
  rand Fld f;
  rand Fld g;
  function void build();
    f = new;
    f.configure(5);
    g = new;
    g.configure(3);
  endfunction
endclass

module t;
  // Fields over their widths
  function automatic int over(Fld f);
    return f.value >= (64'h1 << f.size()) ? 1 : 0;
  endfunction

  initial begin
    Holder h;
    int res;
    int n;
    h = new;
    repeat (10) begin
      res = h.randomize();
      `checkd(res, 1);
      n = 0;
      foreach (h.blk.a[i]) n += over(h.blk.a[i].f);
      foreach (h.blk.b[i]) n += over(h.blk.b[i].f);
      foreach (h.blk.c[i]) n += over(h.blk.c[i].f) + over(h.blk.c[i].g);
      n += over(h.blk.one.f);
      `checkd(n, 0);
      foreach (h.blk.a[i]) `checkd(h.blk.a[i].f.value > 3, 1'b1);
      foreach (h.blk.b[i]) `checkd(h.blk.b[i].f.value != 1, 1'b1);
      foreach (h.blk.c[i]) `checkd(h.blk.c[i].f.value >= h.blk.c[i].g.value, 1'b1);
      `checkd(h.blk.one.f.value > 3, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
