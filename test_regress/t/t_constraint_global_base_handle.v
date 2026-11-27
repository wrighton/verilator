// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Register model: a register randomized only through a base handle, and as a
// rand member of a block
class Obj;
endclass

class Field;
  rand bit [7:0] value;
  constraint c_value {value inside {[1 : 200]};}
endclass

class Reg extends Obj;
  rand Field f;
  function new;
    f = new;
  endfunction
endclass

class Block;
  rand Reg r;
  function new;
    r = new;
  endfunction
endclass

// Three levels of rand members, leaf fields declared in a base class, the
// outermost object randomized through a base handle and through its own
class PointBase;
  rand int unsigned m_x;
  rand int unsigned m_y;
endclass

class Point extends PointBase;
  constraint c_range {
    m_x < 8;
    m_y < 8;
  }
endclass

class End;
  rand Point m_point;
  function new();
    m_point = new;
  endfunction
endclass

class Segment;
  rand End m_first;
  rand End m_second;
  function new();
    m_first = new;
    m_second = new;
  endfunction
  constraint c_diff {
    !((m_first.m_point.m_x == m_second.m_point.m_x)
      && (m_first.m_point.m_y == m_second.m_point.m_y));
  }
endclass

class OuterBase;
  rand int unsigned m_id;
endclass

class Outer extends OuterBase;
  rand Segment m_segment;
  function new();
    m_segment = new;
  endfunction
endclass

class OuterDerived extends Outer;
endclass

// A class randomized through a base class handle, while a derived class is
// randomized directly
class BhPoint;
  rand bit [2:0] x;
endclass

class BhInner;
  rand BhPoint a;
  constraint c_fix {a.x == 3'd5;}
  function new();
    a = new;
  endfunction
endclass

class BhBase;
  rand int unsigned id;
endclass

class BhCfg extends BhBase;
  rand BhInner p;
  function new();
    p = new;
  endfunction
endclass

class BhCfgDerived extends BhCfg;
endclass

module t;
  function automatic void check_segment(Outer c);
    `checkd(c.m_segment.m_first.m_point.m_x < 8, 1'b1);
    `checkd(c.m_segment.m_first.m_point.m_y < 8, 1'b1);
    `checkd(c.m_segment.m_second.m_point.m_x < 8, 1'b1);
    `checkd(c.m_segment.m_first.m_point.m_x == c.m_segment.m_second.m_point.m_x
            && c.m_segment.m_first.m_point.m_y
            == c.m_segment.m_second.m_point.m_y, 1'b0);
  endfunction

  initial begin
    automatic Block blk = new;
    automatic Reg rg = new;
    automatic Obj o = rg;
    automatic Outer sc = new;
    automatic OuterDerived dc = new;
    automatic OuterBase sb;
    automatic BhCfg bc = new;
    automatic BhBase bb = bc;
    automatic BhCfgDerived bd = new;
    automatic int ok;
    automatic int changed = 0;
    automatic bit [7:0] prev;
    repeat (20) begin
      ok = blk.randomize();
      `checkd(ok, 1);
      `checkd(blk.r.f.value inside {[1 : 200]}, 1'b1);
      prev = rg.f.value;
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(rg.f.value inside {[1 : 200]}, 1'b1);
      if (rg.f.value != prev) ++changed;
      sb = sc;
      ok = sb.randomize();
      `checkd(ok, 1);
      check_segment(sc);
      sb = dc;
      ok = sb.randomize();
      `checkd(ok, 1);
      check_segment(dc);
      ok = dc.randomize();
      `checkd(ok, 1);
      check_segment(dc);
      ok = bd.randomize();
      `checkd(ok, 1);
      `checkd(bd.p.a.x, 5);
      ok = bb.randomize();
      `checkd(ok, 1);
      `checkd(bc.p.a.x, 5);
    end
    `checkd(changed > 10, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
