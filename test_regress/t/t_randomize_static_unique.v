// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A unique constraint on a static rand array of the class of a rand member object, or of the
// objects of a rand handle array, holds in the solve of the object holding them

class Elem;
  static rand bit [1:0] arr[4];
  rand bit [3:0] v;
  constraint c {unique {arr};}
endclass

// Randomized by itself
class OwnElem;
  static rand bit [1:0] arr[4];
  constraint c {unique {arr};}
endclass

class ArrayHolder;
  rand Elem a[2];
  constraint k {foreach (a[i]) a[i].v < 4'd9;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class WithElem;
  static rand bit [1:0] arr[4];
  rand bit [3:0] v;
  constraint c {unique {arr};}
endclass

class WithHolder;
  rand WithElem a[2];
  constraint k {foreach (a[i]) a[i].v < 4'd9;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class MemberElem;
  static rand bit [1:0] arr[4];
  rand bit [3:0] v;
  constraint c {unique {arr};}
endclass

class MemberHolder;
  rand MemberElem m;
  constraint k {m.v < 4'd9;}
  function new;
    m = new;
  endfunction
endclass

module t;
  // Number of pairs of equal elements of arr
  function automatic int equalPairs(bit [1:0] arr[4]);
    int count = 0;
    for (int i = 0; i < 4; ++i) begin
      for (int j = i + 1; j < 4; ++j) begin
        if (arr[i] == arr[j]) ++count;
      end
    end
    return count;
  endfunction

  initial begin
    // Of the objects of a handle array
    begin
      automatic ArrayHolder h = new;
      int randomize_result;
      repeat (8) begin
        Elem::arr = '{2'd0, 2'd0, 2'd0, 2'd0};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(equalPairs(Elem::arr), 0);
        foreach (h.a[i]) `checkd(h.a[i].v < 9, 1);
      end
    end

    // With an inline constraint
    begin
      automatic WithHolder h = new;
      int randomize_result;
      repeat (8) begin
        WithElem::arr = '{2'd0, 2'd0, 2'd0, 2'd0};
        randomize_result = h.randomize() with {a[0].v < 4'd5;};
        `checkd(randomize_result, 1);
        `checkd(equalPairs(WithElem::arr), 0);
        `checkd(h.a[0].v < 5, 1);
      end
    end

    // Of a member object
    begin
      automatic MemberHolder h = new;
      int randomize_result;
      repeat (8) begin
        MemberElem::arr = '{2'd0, 2'd0, 2'd0, 2'd0};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(equalPairs(MemberElem::arr), 0);
        `checkd(h.m.v < 9, 1);
      end
    end

    // Of the object itself
    begin
      automatic OwnElem e = new;
      int randomize_result;
      repeat (8) begin
        OwnElem::arr = '{2'd0, 2'd0, 2'd0, 2'd0};
        randomize_result = e.randomize();
        `checkd(randomize_result, 1);
        `checkd(equalPairs(OwnElem::arr), 0);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
