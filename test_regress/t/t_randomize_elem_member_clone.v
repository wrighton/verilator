// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of a rand object member of the objects of a rand handle array that the
// containing class solves are solved by the member's own randomize(), also where the objects'
// class has cloned them, so the clone's ignored items are not reported

class Sub;
  rand bit [4:0] x;
  constraint c_x {x inside {[5'd1 : 5'd2]};}
endclass

class Item;
  rand bit [6:0] v;
  rand Sub s;
  // Reads the member, so the class has the member's constraints cloned; ignored where the
  // containing class solves the objects
  /* verilator lint_off CONSTRAINTIGN */
  constraint c_sub {s.x < 5'd4;}
  /* verilator lint_on CONSTRAINTIGN */
  function new();
    s = new;
  endfunction
endclass

class Holder;
  rand Item a[3];
  constraint c_h {a[1].v == 7'd5;}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// The objects' constraint on their member's field narrows its own: solved with the holder
class WideSub;
  rand bit [4:0] x;
  constraint c_x {x inside {[5'd1 : 5'd10]};}
endclass

class NarrowItem;
  rand bit [6:0] v;
  rand WideSub s;
  constraint c_sub {s.x < 5'd4;}
  function new();
    s = new;
  endfunction
endclass

class NarrowHolder;
  rand NarrowItem a[3];
  constraint c_h {a[1].v == 7'd5;}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Item it = new;
    int randomize_result;
    randomize_result = it.randomize();
    `checkd(randomize_result, 1);
    `checkd(it.s.x inside {[5'd1 : 5'd2]}, 1'b1);
    repeat (16) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.a[1].v, 5);
      foreach (h.a[i]) `checkd(h.a[i].s.x inside {[5'd1 : 5'd2]}, 1'b1);
    end

    begin
      automatic NarrowHolder nh = new;
      repeat (16) begin
        randomize_result = nh.randomize();
        `checkd(randomize_result, 1);
        `checkd(nh.a[1].v, 5);
        foreach (nh.a[i]) `checkd(nh.a[i].s.x inside {[5'd1 : 5'd3]}, 1'b1);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
