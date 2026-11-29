// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of rand class handles forming a cycle of classes, that a constraint or a 'with'
// constraint selects through, have their own constraints, also the objects of a class already
// on the path

typedef class CycB;

class CycA;
  rand bit [7:0] x;
  rand CycB b;
  constraint ca {x < 8'd10;}
endclass

class CycB;
  rand bit [7:0] y;
  rand CycA a;
  constraint cb {y < 8'd10;}
endclass

// Selects back into CycA through CycB
class Back;
  rand CycA a;
  constraint k {a.b.a.x > 8'd3;}
  function new;
    a = new;
    a.b = new;
    a.b.a = new;
  endfunction
endclass

// Selects into CycB on its second round
class Deep;
  rand CycA a;
  constraint k {a.b.a.b.y > 8'd5;}
  function new;
    a = new;
    a.b = new;
    a.b.a = new;
    a.b.a.b = new;
  endfunction
endclass

// Selects no further than the first round: the cycle is not cloned again
class Near;
  rand CycA a;
  constraint k {a.b.y > 8'd2;}
  function new;
    a = new;
    a.b = new;
  endfunction
endclass

// Selects back into CycA only in the 'with' constraints of its randomize() calls
class With;
  rand CycA a;
  function new;
    a = new;
    a.b = new;
    a.b.a = new;
  endfunction
endclass

class WithCaller;
  With m_w;
  function new;
    m_w = new;
  endfunction
  function int go();
    return m_w.randomize() with {a.b.a.x > 8'd5;};
  endfunction
endclass

module t;
  initial begin
    automatic Back bk = new;
    automatic Deep dp = new;
    automatic Near nr = new;
    automatic With wt = new;
    automatic WithCaller wc = new;
    int ok;
    repeat (16) begin
      ok = bk.randomize();
      `checkd(ok, 1);
      `checkd(bk.a.x < 10, 1'b1);
      `checkd(bk.a.b.y < 10, 1'b1);
      `checkd(bk.a.b.a.x > 3 && bk.a.b.a.x < 10, 1'b1);
      ok = dp.randomize();
      `checkd(ok, 1);
      `checkd(dp.a.x < 10 && dp.a.b.y < 10 && dp.a.b.a.x < 10, 1'b1);
      `checkd(dp.a.b.a.b.y > 5 && dp.a.b.a.b.y < 10, 1'b1);
      ok = nr.randomize();
      `checkd(ok, 1);
      `checkd(nr.a.x < 10, 1'b1);
      `checkd(nr.a.b.y > 2 && nr.a.b.y < 10, 1'b1);
      ok = wt.randomize() with {a.b.a.x > 8'd3;};
      `checkd(ok, 1);
      `checkd(wt.a.x < 10 && wt.a.b.y < 10, 1'b1);
      `checkd(wt.a.b.a.x > 3 && wt.a.b.a.x < 10, 1'b1);
      ok = wc.go();
      `checkd(ok, 1);
      `checkd(wc.m_w.a.b.a.x > 5 && wc.m_w.a.b.a.x < 10, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
