// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  rand bit [6:0] val;
endclass

class Hold;
  rand Item h;
endclass

typedef struct {
  Item p;
  rand bit [4:0] a;
} st_t;

class Guard;
  rand Item h;
  Item t;
  rand bit [14:0] x;
  constraint c_if {if (h != null) h.val < 5;}
  constraint c_impl {(h == t) -> x < 100;}
  function new();
    h = new;
  endfunction
endclass

class Arrays;
  rand Item h[3:1];
  Item t[3:1];
  rand Item a[int];
  Item ta[int];
  rand Hold o;
  rand st_t st;
  Item s;
  constraint c_fixed {h == t;}
  constraint c_assoc {a == ta;}
  constraint c_elem {h[2] != null;}
  constraint c_nested {o.h == s;}
  constraint c_field {st.p == s;}
endclass

module t;
  initial begin
    begin
      automatic Guard g = new;
      automatic int ok;
      automatic int seen_big = 0;
      automatic int seen_val = 0;
      repeat (20) begin
        ok = g.randomize();
        `checkd(ok, 1);
        `checkd(g.h.val < 5, 1);
        if (g.x >= 100) seen_big = 1;
      end
      `checkd(seen_big, 1);
      g.t = g.h;
      repeat (20) begin
        ok = g.randomize();
        `checkd(ok, 1);
        `checkd(g.x < 100, 1);
        if (g.h.val != 0) seen_val = 1;
      end
      `checkd(seen_val, 1);
      g.h.rand_mode(0);
      ok = g.randomize();
      `checkd(ok, 1);
      `checkd(g.x < 100, 1);
    end
    begin
      automatic Arrays r = new;
      automatic int ok;
      foreach (r.h[i]) begin
        r.h[i] = new;
        r.t[i] = r.h[i];
        r.a[-i] = r.h[i];
      end
      r.ta = r.a;
      r.o = new;
      r.s = r.h[1];
      r.o.h = r.s;
      r.st.p = r.s;
      ok = r.randomize();
      `checkd(ok, 1);
      r.ta[-2] = new;
      ok = r.randomize();
      `checkd(ok, 0);
      r.ta[-2] = r.a[-2];
      r.t[3] = null;
      ok = r.randomize();
      `checkd(ok, 0);
      ok = r.randomize() with {h[3] == null;};
      `checkd(ok, 0);
      r.c_fixed.constraint_mode(0);
      ok = r.randomize();
      `checkd(ok, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
