// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fixed-size array members of the objects of a rand handle array that the containing object
// solves are solved with them, by the objects' constraints and the containing object's

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] vals[3];
  constraint c_vals {foreach (vals[i]) vals[i] < 8'd10;}
  constraint c_cross {v + vals[0] < 8'd200;}
endclass

// An array whose rand_mode is off in an object is state: kept, with the solve reading it
class Linked;
  rand bit [7:0] v;
  rand bit [7:0] vals[3];
  constraint c_link {
    vals[1] == vals[0] + 8'd1;
    vals[2] != 8'd7;
  }
endclass

class LinkedHolder;
  rand Linked arr[2];
  constraint c {foreach (arr[i]) arr[i].v < 8'd100;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class Holder;
  rand Elem arr[3];
  constraint c {
    foreach (arr[i]) arr[i] != null -> arr[i].v < 8'd100;
    arr[0].vals[1] == 8'd7;
  }
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// An array of the objects that only inline constraints read
class InlineElem;
  rand bit [7:0] v;
  rand bit [7:0] vals[3];
endclass

class InlineHolder;
  rand InlineElem arr[2];
  constraint c {foreach (arr[i]) arr[i].v < 8'd100;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// Of a dynamic array of handles
class DynHolder;
  rand InlineElem arr[];
  constraint c {foreach (arr[i]) arr[i].v < 8'd100;}
  function new();
    arr = new[2];
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic DynHolder dh = new;
    automatic Holder h = new;
    automatic LinkedHolder lh = new;
    automatic InlineHolder ih = new;
    int randomize_result;
    int changes;
    bit [7:0] last;

    // An array whose rand_mode is off in an object keeps its values
    h.arr[2].vals.rand_mode(0);
    h.arr[2].vals = '{8'd1, 8'd2, 8'd3};
    // A null object has none
    h.arr[1] = null;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.arr[i]) begin
        if (h.arr[i] == null) continue;
        foreach (h.arr[i].vals[k]) `checkd(h.arr[i].vals[k] < 10, 1);
        `checkd(h.arr[i].v + h.arr[i].vals[0] < 200, 1);
      end
      `checkd(h.arr[0].vals[1], 7);
      `checkd(h.arr[2].vals[0], 1);
      `checkd(h.arr[2].vals[2], 3);
      if (h.arr[0].vals[2] != last) ++changes;
      last = h.arr[0].vals[2];
    end
    `checkd(changes > 10, 1);

    // The holder's constraint reading a kept element: holds, or the call fails
    h.arr[2].vals[1] = 8'd7;
    h.arr[2].vals[0] = 8'd7;
    h.arr[2].vals[2] = 8'd7;
    randomize_result = h.randomize();
    `checkd(randomize_result, 1);
    h.arr[0].vals.rand_mode(0);
    h.arr[0].vals[1] = 8'd8;
    randomize_result = h.randomize();
    `checkd(randomize_result, 0);
    `checkd(h.arr[0].vals[1], 8);
    h.arr[0].vals.rand_mode(1);

    // The object's own constraints reading a kept array
    lh.arr[1].vals.rand_mode(0);
    lh.arr[1].vals = '{8'd1, 8'd2, 8'd4};
    randomize_result = lh.randomize();
    `checkd(randomize_result, 1);
    `checkd(lh.arr[1].vals[1], 2);
    `checkd(lh.arr[0].vals[1], lh.arr[0].vals[0] + 1);
    lh.arr[1].vals = '{8'd1, 8'd3, 8'd4};
    randomize_result = lh.randomize();
    `checkd(randomize_result, 0);
    `checkd(lh.arr[1].vals[1], 3);

    repeat (16) begin
      randomize_result = ih.randomize() with {
        arr[1].vals[2] == 8'd9;
        arr[0].vals[0] < 8'd4;
      };
      `checkd(randomize_result, 1);
      `checkd(ih.arr[1].vals[2], 9);
      `checkd(ih.arr[0].vals[0] < 4, 1);
      `checkd(ih.arr[0].v < 100, 1);
    end
    repeat (16) begin
      randomize_result = dh.randomize() with {
        arr[1].vals[2] == 8'd6;
        arr[0].vals[0] < 8'd3;
      };
      `checkd(randomize_result, 1);
      `checkd(dh.arr[1].vals[2], 6);
      `checkd(dh.arr[0].vals[0] < 3, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
