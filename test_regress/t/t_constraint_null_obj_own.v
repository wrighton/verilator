// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of the object of a null rand class handle do not apply, there being no object
// (IEEE 1800-2023 18.4)

class Obj;
  rand bit [3:0] x;
  constraint c_o {x > 4'd3;}
endclass

class Holder;
  rand Obj h;
  rand bit [3:0] y;
  constraint c_h {y < 4'd5;}
endclass

class GuardHolder;
  rand Obj h;
  rand bit [3:0] y;
  constraint c_g {if (h != null) h.x == y;}
endclass

class Outer;
  rand Holder hh;
  rand bit [3:0] z;
  constraint c_z {z != 4'd0;}
endclass

module t;
  initial begin
    automatic Holder a = new;
    automatic GuardHolder g = new;
    automatic Outer n = new;
    int ok;
    repeat (2) begin
      ok = a.randomize();
      `checkd(ok, 1);
      `checkd(a.y < 4'd5, 1);
    end
    a.h = new;
    repeat (4) begin
      ok = a.randomize();
      `checkd(ok, 1);
      `checkd(a.h.x > 4'd3, 1);
    end
    ok = g.randomize();
    `checkd(ok, 1);
    g.h = new;
    repeat (4) begin
      ok = g.randomize();
      `checkd(ok, 1);
      `checkd(g.h.x > 4'd3, 1);
      `checkd(g.h.x, g.y);
    end
    ok = n.randomize();
    `checkd(ok, 1);
    n.hh = new;
    repeat (2) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.hh.y < 4'd5, 1);
      `checkd(n.z != 4'd0, 1);
    end
    n.hh.h = new;
    repeat (4) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.hh.h.x > 4'd3, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
