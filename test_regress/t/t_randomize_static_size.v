// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of a static rand array, one for all the objects, constrained by its class, solved
// with the object holding an object of the class, or with the object itself

class QueueElem;
  static rand bit [7:0] q[$];
  rand bit [3:0] v;
  constraint c {
    q.size() == 3;
    foreach (q[i]) q[i] < 8'd10;
  }
endclass

class QueueHolder;
  rand QueueElem m;
  rand bit [3:0] w;
  constraint k {w < 4'd9;}
  function new;
    m = new;
  endfunction
endclass

class DynElem;
  static rand bit [7:0] d[];
  rand bit [3:0] v;
  constraint c {
    d.size() inside {[2 : 4]};
    foreach (d[i]) d[i] > 8'd200;
  }
endclass

class DynHolder;
  rand DynElem m;
  rand DynElem n;
  function new;
    m = new;
    n = new;
  endfunction
endclass

// Constrained by a class holding a handle to no object of the array's class: the size is held
class SizedElem;
  static rand bit [7:0] q[$];
endclass

class SizedHolder;
  rand SizedElem m;
  constraint c {SizedElem::q.size() == 3;}
endclass

// Read by the inline constraints of a class holding no handle to its class: its size
class SizeReader;
  rand bit [3:0] b;
  constraint c {b < 4'd5;}
endclass

module t;
  initial begin
    // Of a member object
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
        `checkd(h.w < 9, 1);
      end
    end

    // With an inline constraint
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = h.randomize() with {w > 4'd2;};
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
        `checkd(h.w > 2 && h.w < 9, 1);
      end
    end

    // Of the object itself
    begin
      automatic QueueElem e = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = e.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
      end
    end

    // Of two member objects
    begin
      automatic DynHolder h = new;
      int randomize_result;
      bit [7:0] sizes;
      sizes = 0;
      repeat (24) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(DynElem::d.size() >= 2 && DynElem::d.size() <= 4, 1);
        foreach (DynElem::d[i]) `checkd(DynElem::d[i] > 200, 1);
        sizes[DynElem::d.size()] = 1;
      end
      `checkd(sizes, 8'b11100);
    end
    // Held while no object is reached
    begin
      automatic SizedHolder h = new;
      int randomize_result;
      SizedElem::q = '{8'd1, 8'd2, 8'd3};
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizedElem::q.size(), 3);
      SizedElem::q = '{8'd1, 8'd2, 8'd3, 8'd4};
      randomize_result = h.randomize();
      `checkd(randomize_result, 0);
      `checkd(SizedElem::q.size(), 4);
      h.m = new;
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizedElem::q.size(), 3);
    end
    // Read as the size it has by the inline constraints of another class
    begin
      automatic SizeReader r = new;
      int randomize_result;
      QueueElem::q = '{8'd1, 8'd2, 8'd3};
      randomize_result = r.randomize() with {b == 4'(QueueElem::q.size());};
      `checkd(randomize_result, 1);
      `checkd(r.b, 3);
      `checkd(QueueElem::q.size(), 3);
      randomize_result = r.randomize() with {QueueElem::q.size() == 5;};
      `checkd(randomize_result, 0);
      `checkd(QueueElem::q.size(), 3);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
