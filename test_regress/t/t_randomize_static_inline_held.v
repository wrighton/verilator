// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inline constraints through a rand member object whose class constraint reads its own static
// rand member, where a randomize() with of an object of that class also exists

class Elem;
  static rand bit [3:0] s;
  rand bit [3:0] v;
  constraint c {v != s;}
endclass

class Holder;
  rand Elem e;
  function new;
    e = new;
  endfunction
  function int randomizeElem(Elem x);
    return x.randomize() with {v < 4'd3;};
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    int randomize_result;

    // Through the member object
    repeat (8) begin
      randomize_result = h.randomize() with {e.v < 4'd3;};
      `checkd(randomize_result, 1);
      `checkd(h.e.v < 3, 1);
      `checkd(h.e.v != Elem::s, 1);
    end

    // Of the object itself
    repeat (8) begin
      randomize_result = h.randomizeElem(h.e);
      `checkd(randomize_result, 1);
      `checkd(h.e.v < 3, 1);
      `checkd(h.e.v != Elem::s, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
