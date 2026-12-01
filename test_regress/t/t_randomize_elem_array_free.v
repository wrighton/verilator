// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Fixed-size arrays of the objects of a rand handle array that no constraint reads are
// randomized as basic values, not as variables of the solve of the containing object

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] vals[256];
endclass

class Holder;
  rand Elem arr[16];
  constraint c {foreach (arr[i]) arr[i].v < 8'd100;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// Another object whose inline constraints read such an array as state
class Reader;
  rand bit [7:0] x;
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Reader reader = new;
    int randomize_result;
    int changes;
    bit [7:0] last;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.arr[i]) `checkd(h.arr[i].v < 100, 1);
      if (h.arr[15].vals[255] != last) ++changes;
      last = h.arr[15].vals[255];
    end
    `checkd(changes > 10, 1);
    randomize_result = reader.randomize() with {x == h.arr[3].vals[7];};
    `checkd(randomize_result, 1);
    `checkd(reader.x, h.arr[3].vals[7]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
