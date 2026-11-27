// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints reading through paths of nine class handles, with a handle on the path null in turn:
// of a class and of a class extending it that redeclares the handle, of the same type, of the same
// class name in another package, of classes of the same names in two packages, and of names that
// differ by an underscore moved between the class and the handle; of a path ending in an array of
// handles; of a path from a static variable, in a class constraint and in std::randomize() with;
// and of a path from a local variable. A read through a null handle fails randomize() (IEEE
// 1800-2023 18.5.12), and a guard that is false keeps the read out.

class Leaf;
  rand bit [7:0] v;
  rand bit [7:0] w;
  bit [7:0] k = 9;
endclass
class N7;
  rand Leaf n;
  function new();
    n = new;
  endfunction
endclass
class N6;
  rand N7 n;
  function new();
    n = new;
  endfunction
endclass
class N5;
  rand N6 n;
  function new();
    n = new;
  endfunction
endclass
class N4;
  rand N5 n;
  function new();
    n = new;
  endfunction
endclass
class N3;
  rand N4 n;
  function new();
    n = new;
  endfunction
endclass
class N2;
  rand N3 n;
  function new();
    n = new;
  endfunction
endclass
class N1;
  rand N2 n;
  function new();
    n = new;
  endfunction
endclass
class N0;
  rand N1 n;
  function new();
    n = new;
  endfunction
endclass
package p;
  class C;
    rand N0 h;
    rand bit [7:0] x;
    bit sx;
    constraint c_base {if (sx) x == h.n.n.n.n.n.n.n.n.v;}
    function new();
      h = new;
    endfunction
  endclass
endpackage

// Of the name of its base, redeclaring the handle of the same type
class C extends p::C;
  rand N0 h;
  rand bit [7:0] y;
  bit sy;
  constraint c_derived {if (sy) y == h.n.n.n.n.n.n.n.n.w + 8'd1;}
  function new();
    super.new();
    h = new;
  endfunction
endclass

package pa;
  class Leaf;
    rand bit [7:0] v;
  endclass
  class N7;
    rand Leaf n;
    function new();
      n = new;
    endfunction
  endclass
  class N6;
    rand N7 n;
    function new();
      n = new;
    endfunction
  endclass
  class N5;
    rand N6 n;
    function new();
      n = new;
    endfunction
  endclass
  class N4;
    rand N5 n;
    function new();
      n = new;
    endfunction
  endclass
  class N3;
    rand N4 n;
    function new();
      n = new;
    endfunction
  endclass
  class N2;
    rand N3 n;
    function new();
      n = new;
    endfunction
  endclass
  class N1;
    rand N2 n;
    function new();
      n = new;
    endfunction
  endclass
  class N0;
    rand N1 n;
    function new();
      n = new;
    endfunction
  endclass
  class D;
    rand N0 h;
    rand bit [7:0] x;
    bit sx;
    constraint c_pa {if (sx) x == h.n.n.n.n.n.n.n.n.v;}
    function new();
      h = new;
    endfunction
  endclass
endpackage
package pb;
  class Leaf;
    rand bit [7:0] w;
  endclass
  class N7;
    rand Leaf n;
    function new();
      n = new;
    endfunction
  endclass
  class N6;
    rand N7 n;
    function new();
      n = new;
    endfunction
  endclass
  class N5;
    rand N6 n;
    function new();
      n = new;
    endfunction
  endclass
  class N4;
    rand N5 n;
    function new();
      n = new;
    endfunction
  endclass
  class N3;
    rand N4 n;
    function new();
      n = new;
    endfunction
  endclass
  class N2;
    rand N3 n;
    function new();
      n = new;
    endfunction
  endclass
  class N1;
    rand N2 n;
    function new();
      n = new;
    endfunction
  endclass
  class N0;
    rand N1 n;
    function new();
      n = new;
    endfunction
  endclass
  class D extends pa::D;
    rand N0 h;
    rand bit [7:0] y;
    bit sy;
    constraint c_pb {if (sy) y == h.n.n.n.n.n.n.n.n.w + 8'd1;}
    function new();
      super.new();
      h = new;
    endfunction
  endclass
endpackage
// Of a class extending it, of its name with an underscore, through a member of the other's name
// with an underscore
class A_;
  rand N0 h;
  rand bit [7:0] x;
  bit sx;
  constraint c_x {if (sx) x == h.n.n.n.n.n.n.n.n.v;}
  function new();
    h = new;
  endfunction
endclass

class A extends A_;
  rand N0 _h;
  rand bit [7:0] y;
  bit sy;
  constraint c_y {if (sy) y == _h.n.n.n.n.n.n.n.n.w + 8'd1;}
  function new();
    super.new();
    _h = new;
  endfunction
endclass

class ArrayEnd;
  rand N1 h[2];
  constraint c_array {foreach (h[i]) h[i].n.n.n.n.n.n.n.v == 8'd3 + 8'(i);}
  function new();
    foreach (h[i]) h[i] = new;
  endfunction
endclass

class Static;
  static N0 s;
  rand bit [7:0] x;
  constraint c_static {x == s.n.n.n.n.n.n.n.n.k;}
  static function int withRandomize();
    bit [7:0] z;
    int r = std::randomize(z) with {z == s.n.n.n.n.n.n.n.n.k + 8'd1;};
    return r * 1000 + int'(z);
  endfunction
endclass

module t;
  initial begin
    automatic int r;
    // randomize() by the guards on, and by the null handle: none, on the base's path, on the
    // derived's path
    automatic int exp[4][3] = '{'{1, 1, 1}, '{1, 1, 0}, '{1, 0, 1}, '{1, 0, 0}};
    for (int sel = 0; sel < 4; ++sel) begin
      for (int which = 0; which < 3; ++which) begin
        automatic C c = new;
        automatic p::C b = c;
        automatic pb::D pd = new;
        automatic pa::D pbase = pd;
        automatic A a = new;
        {c.sx, c.sy} = sel[1:0];
        {pd.sx, pd.sy} = sel[1:0];
        {a.sx, a.sy} = sel[1:0];
        if (which == 1) begin
          b.h.n.n.n = null;
          pbase.h.n.n.n = null;
          a.h.n.n.n = null;
        end
        if (which == 2) begin
          c.h.n.n.n = null;
          pd.h.n.n.n = null;
          a._h.n.n.n = null;
        end
        r = c.randomize();
        `checkd(r, exp[sel][which]);
        r = pd.randomize();
        `checkd(r, exp[sel][which]);
        r = a.randomize();
        `checkd(r, exp[sel][which]);
        if (which == 0) begin
          if (c.sx) `checkd(c.x, b.h.n.n.n.n.n.n.n.n.v);
          if (c.sy) `checkd(c.y, c.h.n.n.n.n.n.n.n.n.w + 8'd1);
          if (pd.sx) `checkd(pd.x, pbase.h.n.n.n.n.n.n.n.n.v);
          if (pd.sy) `checkd(pd.y, pd.h.n.n.n.n.n.n.n.n.w + 8'd1);
          if (a.sx) `checkd(a.x, a.h.n.n.n.n.n.n.n.n.v);
          if (a.sy) `checkd(a.y, a._h.n.n.n.n.n.n.n.n.w + 8'd1);
        end
      end
    end
    begin
      automatic ArrayEnd a = new;
      r = a.randomize();
      `checkd(r, 1);
      `checkd(a.h[0].n.n.n.n.n.n.n.v, 3);
      `checkd(a.h[1].n.n.n.n.n.n.n.v, 4);
    end
    for (int which = 0; which < 4; ++which) begin
      automatic Static s = new;
      Static::s = new;
      case (which)
        1: Static::s = null;
        2: Static::s.n.n.n = null;
        3: Static::s.n.n.n.n.n.n.n = null;
        default: ;
      endcase
      r = s.randomize();
      `checkd(r, int'(which == 0));
      `checkd(s.x, which == 0 ? 9 : 0);
      r = Static::withRandomize();
      `checkd(r, which == 0 ? 1010 : 0);
    end
    begin
      automatic N0 local0 = new;
      automatic bit [7:0] y;
      r = std::randomize(y) with {y == local0.n.n.n.n.n.n.n.n.k + 8'd2;};
      `checkd(r, 1);
      `checkd(y, 11);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
