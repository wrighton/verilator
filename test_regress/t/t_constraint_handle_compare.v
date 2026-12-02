// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints comparing class handles, as 'p != null' or 'a == b': the handles are state, not
// chosen by the solver, even when they are rand handles

class Item;
  rand bit [7:0] v;
  constraint c_v {v > 8'd10; v < 8'd100;}
endclass

class Holder;
  rand bit [7:0] x;
  rand Item p;
  constraint c_p {
    p != null -> x < p.v;
    p == null -> x == 8'd5;
  }
endclass

class Pair;
  rand bit [7:0] x;
  rand Item a;
  rand Item b;
  constraint c_ab {a == b -> x == 8'd7;}
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Pair pr = new;
    int ok;
    h.p = new;
    repeat (10) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.p.v > 10 && h.p.v < 100, 1'b1);
      `checkd(h.x < h.p.v, 1'b1);
    end
    // Equal handles
    pr.a = new;
    pr.b = pr.a;
    repeat (4) begin
      ok = pr.randomize();
      `checkd(ok, 1);
      `checkd(pr.x, 7);
    end
    // Different handles: x is free
    pr.b = new;
    ok = pr.randomize();
    `checkd(ok, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
