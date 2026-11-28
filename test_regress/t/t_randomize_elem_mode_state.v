// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A field of an object of a rand handle array whose rand_mode is off in the object is a state
// variable of the solve of the containing object (IEEE 1800-2023 18.8): it keeps its value,
// which the constraints read, and randomize() fails if they don't hold with it

class Elem;
  rand bit [3:0] w;
  rand bit [3:0] u;
  constraint c_w {w < 4'd8;}
endclass

class Holder;
  rand Elem arr[2];
  constraint c {
    foreach (arr[i]) arr[i].w < 4'd8;
    arr[1].u == arr[1].w;
  }
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    int randomize_result;
    int changes;
    bit [3:0] last;

    h.arr[1].w.rand_mode(0);
    h.arr[1].w = 4'd5;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.arr[1].w, 5);
      `checkd(h.arr[1].u, 5);
      `checkd(h.arr[0].w < 8, 1);
      if (h.arr[0].w != last) ++changes;
      last = h.arr[0].w;
    end
    `checkd(changes > 10, 1);

    // A value the constraints don't allow fails the call, which keeps it
    h.arr[1].w = 4'd9;
    randomize_result = h.randomize();
    `checkd(randomize_result, 0);
    `checkd(h.arr[1].w, 9);

    h.arr[1].w.rand_mode(1);
    repeat (5) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.arr[1].w < 8, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
