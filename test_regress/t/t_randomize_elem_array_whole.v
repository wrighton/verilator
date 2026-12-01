// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fixed-size arrays of values of the objects of a rand handle array, which the solve of the
// object holding the array has, read as a whole by its constraints, by an array method or an
// equality, and by inline constraints

class Elem;
  rand bit [6:0] vals[3:1];
endclass

class Holder;
  rand Elem ar[1:2];
  constraint c_sum {ar[1].vals.sum() with (int'(item)) < 8;}
  constraint c_eq {ar[1].vals == ar[2].vals;}
  constraint c_elem {foreach (ar[i]) ar[i].vals[2] < 7'd20;}
  function new();
    foreach (ar[i]) ar[i] = new;
  endfunction
endclass

class SumHolder;
  rand Elem ar[2];
  constraint c {foreach (ar[i]) ar[i].vals.sum() with (int'(item)) == 12;}
  function new();
    foreach (ar[i]) ar[i] = new;
  endfunction
endclass

module t;
  function automatic int sum(Elem e);
    int s = 0;
    foreach (e.vals[k]) s += int'(e.vals[k]);
    return s;
  endfunction
  initial begin
    automatic Holder h = new;
    automatic SumHolder sh = new;
    int ok;
    repeat (10) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(sum(h.ar[1]) < 8, 1);
      `checkd(h.ar[1].vals == h.ar[2].vals, 1);
      `checkd(h.ar[2].vals[2] < 20, 1);
      ok = sh.randomize();
      `checkd(ok, 1);
      foreach (sh.ar[i]) `checkd(sum(sh.ar[i]), 12);
      ok = h.randomize() with {ar[2].vals.sum() with (int'(item)) > 2;};
      `checkd(ok, 1);
      `checkd(sum(h.ar[2]) > 2, 1);
      `checkd(sum(h.ar[1]) < 8, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
