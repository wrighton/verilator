// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fixed-size arrays of values of the objects of a rand handle array of a member object,
// which the solve of the object holding that member has, with the constraints of the objects,
// of the member object, and of the holding object, and kept while their rand_mode is off

class Elem;
  rand bit [6:0] vals[3];
  constraint c {foreach (vals[i]) vals[i] < 10;}
endclass

class Mid;
  rand Elem arr[2];
  constraint c {foreach (arr[i]) arr[i].vals[1] > 2;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class Holder;
  rand Mid m;
  constraint c {m.arr[0].vals[2] == 7;}
  function new();
    m = new;
  endfunction
endclass

// Not reading them itself
class FreeHolder;
  rand Mid m;
  function new();
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic FreeHolder fh = new;
    int ok;
    repeat (10) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.m.arr[0].vals[2], 7);
      foreach (h.m.arr[i]) begin
        foreach (h.m.arr[i].vals[k]) `checkd(h.m.arr[i].vals[k] < 10, 1);
        `checkd(h.m.arr[i].vals[1] > 2, 1);
      end
      ok = fh.randomize();
      `checkd(ok, 1);
      foreach (fh.m.arr[i]) begin
        foreach (fh.m.arr[i].vals[k]) `checkd(fh.m.arr[i].vals[k] < 10, 1);
        `checkd(fh.m.arr[i].vals[1] > 2, 1);
      end
    end
    // An array whose rand_mode is off keeps its values, which the solve reads
    h.m.arr[1].vals = '{3, 4, 5};
    h.m.arr[1].vals.rand_mode(0);
    repeat (10) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.m.arr[1].vals[0], 3);
      `checkd(h.m.arr[1].vals[1], 4);
      `checkd(h.m.arr[1].vals[2], 5);
      `checkd(h.m.arr[0].vals[2], 7);
      foreach (h.m.arr[0].vals[k]) `checkd(h.m.arr[0].vals[k] < 10, 1);
    end
    h.m.arr[1].vals[1] = 1;
    ok = h.randomize();
    `checkd(ok, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
