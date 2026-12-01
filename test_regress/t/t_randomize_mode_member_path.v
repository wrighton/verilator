// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading a field, with rand_mode() used, of a member object of an object of a
// rand handle array or of a rand handle

class Item;
  rand bit [3:0] v;
endclass

class Elem;
  rand Item h;
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[2];
  rand Elem e;
  constraint c_a {foreach (a[i]) a[i].h.v > 4'd10;}
  constraint c_e {e.h.v < 4'd3;}
  function new;
    foreach (a[i]) a[i] = new;
    e = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder hd = new;
    int ok;

    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      foreach (hd.a[i]) `checkd(hd.a[i].h.v > 10, 1);
      `checkd(hd.e.h.v < 3, 1);
    end

    // Off: kept; on again: randomized
    hd.e.h.v = 4'd1;
    hd.e.h.v.rand_mode(0);
    hd.a[0].h.v.rand_mode(1);
    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      foreach (hd.a[i]) `checkd(hd.a[i].h.v > 10, 1);
      `checkd(hd.e.h.v, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
