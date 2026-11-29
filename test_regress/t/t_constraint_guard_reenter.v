// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Constraint guards over handle states, holding implications on a random variable, which are
// formatted as guards of their own within the guard

class O;
  bit en;
endclass

class ImplyEq;
  rand bit p;
  rand O a;
  rand O b;
  rand O c;
  rand bit [3:0] k;
  constraint cp {p == 1;}
  constraint cc {
    if ((p || a.en) && (((p -> b.en) == 1'b1) || (p && c.en))) k == 3;
    else k == 4;
  }
endclass

class ImplyCond;
  rand bit p;
  rand O a;
  rand O b;
  rand O c;
  rand bit [3:0] k;
  constraint cp {p == 1;}
  constraint cc {
    if ((p || a.en) && ((p -> (b.en ? c.en : a.en)) == 1'b1)) k == 3;
    else k == 4;
  }
endclass

class ImplyReduce;
  rand bit p;
  rand O a;
  rand O q[2];
  rand bit [3:0] k;
  constraint cp {p == 1;}
  constraint cc {
    if ((p || a.en) && ((p -> (q.sum() with (int'(item.en)) > 1)) == 1'b1)) k == 3;
    else k == 4;
  }
endclass

module t;
  int ok;
  ImplyEq ie;
  ImplyCond ic;
  ImplyReduce ir;

  initial begin
    ie = new;
    ie.a = new;
    ie.b = new;
    ie.c = new;
    ie.b.en = 1;
    ok = ie.randomize();
    `checkd(ok, 1);
    `checkd(ie.k, 3);
    ie.b.en = 0;
    ok = ie.randomize();
    `checkd(ok, 1);
    `checkd(ie.k, 4);

    ic = new;
    ic.a = new;
    ic.b = new;
    ic.c = new;
    ic.b.en = 1;
    ic.c.en = 1;
    ok = ic.randomize();
    `checkd(ok, 1);
    `checkd(ic.k, 3);
    ic.c.en = 0;
    ok = ic.randomize();
    `checkd(ok, 1);
    `checkd(ic.k, 4);

    ir = new;
    ir.a = new;
    ir.q[0] = new;
    ir.q[1] = new;
    ir.q[0].en = 1;
    ir.q[1].en = 1;
    ok = ir.randomize();
    `checkd(ok, 1);
    `checkd(ir.k, 3);
    ir.q[1].en = 0;
    ok = ir.randomize();
    `checkd(ok, 1);
    `checkd(ir.k, 4);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
