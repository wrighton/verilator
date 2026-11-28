// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Obj;
  rand bit [5:0] x;
  bit en;
endclass

// Reads through a rand handle under guards comparing it with null (IEEE 1800-2023 18.5.12)
class Direct;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {
    if (h != null) h.x > 6'd10;
    y < 6'd9;
  }
endclass
class Else;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {
    if (h == null) y == 6'd3;
    else y == h.x;
  }
endclass
class Impl;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {(h != null) -> y == h.x;}
endclass
// A guard reading a state member, evaluated only where the comparison holds
class AndGuard;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {
    if (h != null && h.en) y == 6'd1;
    else y == 6'd2;
  }
endclass

// A guard reading a state member through a null handle is an evaluation error
class StateGuard;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {
    if (h.en) y == 6'd1;
    else y == 6'd2;
  }
endclass
class StateImpl;
  rand Obj h;
  rand bit [5:0] y;
  constraint c_h {h.en -> y == 6'd1;}
endclass
class StateHandle;
  Obj s;
  rand bit [5:0] y;
  constraint c_s {
    if (s.en) y == 6'd1;
    else y == 6'd2;
  }
endclass
// A condition of alternating '&&' and '||' over handle reads, which is checked by statements
class StateAlt;
  Obj a, b, c, d;
  rand bit [5:0] y;
  constraint c_alt {
    if (((a.en || b.en) && c.en) || d.en) y == 6'd1;
    else y == 6'd2;
  }
endclass

module t;
  initial begin
    automatic Direct d = new;
    automatic Else e = new;
    automatic Impl i = new;
    automatic AndGuard a = new;
    automatic StateGuard sg = new;
    automatic StateImpl si = new;
    automatic StateHandle sh = new;
    automatic StateAlt sa = new;
    int ok;

    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(d.y < 6'd9, 1'b1);
    d.h = new;
    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(d.h.x > 6'd10, 1'b1);

    ok = e.randomize();
    `checkd(ok, 1);
    `checkd(e.y, 6'd3);
    e.h = new;
    ok = e.randomize();
    `checkd(ok, 1);
    `checkd(e.y, e.h.x);

    ok = i.randomize();
    `checkd(ok, 1);
    i.h = new;
    ok = i.randomize();
    `checkd(ok, 1);
    `checkd(i.y, i.h.x);

    ok = a.randomize();
    `checkd(ok, 1);
    `checkd(a.y, 6'd2);
    a.h = new;
    a.h.en = 1'b1;
    ok = a.randomize();
    `checkd(ok, 1);
    `checkd(a.y, 6'd1);

    ok = sg.randomize();
    `checkd(ok, 0);
    sg.h = new;
    sg.h.en = 1'b1;
    ok = sg.randomize();
    `checkd(ok, 1);
    `checkd(sg.y, 6'd1);

    ok = si.randomize();
    `checkd(ok, 0);
    si.h = new;
    si.h.en = 1'b1;
    ok = si.randomize();
    `checkd(ok, 1);
    `checkd(si.y, 6'd1);

    ok = sh.randomize();
    `checkd(ok, 0);
    sh.s = new;
    ok = sh.randomize();
    `checkd(ok, 1);
    `checkd(sh.y, 6'd2);

    sa.a = new;
    sa.b = new;
    sa.c = new;
    sa.d = new;
    sa.a.en = 1'b1;
    sa.c.en = 1'b1;
    ok = sa.randomize();
    `checkd(ok, 1);
    `checkd(sa.y, 6'd1);
    sa.a.en = 1'b0;
    ok = sa.randomize();
    `checkd(ok, 1);
    `checkd(sa.y, 6'd2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
