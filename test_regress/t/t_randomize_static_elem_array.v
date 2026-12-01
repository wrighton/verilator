// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A static rand unpacked array of the class of the objects of a rand handle array, which their
// constraints read, is solved with the object holding them and written back

class FixElem;
  static rand bit [7:0] arr[3];
  rand bit [3:0] v;
  constraint c {
    arr[0] < 8'd5;
    arr[2] > 8'd250;
  }
endclass

class FixHolder;
  rand FixElem a[2];
  constraint k {foreach (a[i]) a[i].v < 4'd9;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Holding no constraint of its own
class FixPlainHolder;
  rand FixElem a[2];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class DynElem;
  static rand bit [7:0] d[];
  rand bit [3:0] v;
  constraint c {foreach (d[i]) d[i] > 8'd200;}
endclass

class DynHolder;
  rand DynElem a[2];
  constraint k {foreach (a[i]) a[i].v < 4'd9;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Sized by its class's constraint
class QueueElem;
  static rand bit [7:0] q[$];
  rand bit [3:0] v;
  constraint c {
    q.size() == 3;
    foreach (q[i]) q[i] < 8'd10;
  }
endclass

class QueueHolder;
  rand QueueElem a[2];
  constraint k {foreach (a[i]) a[i].v < 4'd9;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// With its rand_mode off, a static rand array keeps its values, which the constraints read: of
// the class itself, and of another class
class ModeOwn;
  static rand bit [7:0] s[$];
  constraint c {foreach (s[i]) s[i] < 8'd20;}
endclass

class ModeElem;
  static rand bit [7:0] q[$];
endclass

class ModeHolder;
  rand ModeElem m;
  constraint c {foreach (ModeElem::q[i]) ModeElem::q[i] < 8'd20;}
  function new;
    m = new;
  endfunction
endclass

module t;
  initial begin
    // Of a fixed-size array
    begin
      automatic FixHolder h = new;
      int randomize_result;
      repeat (8) begin
        FixElem::arr = '{8'd9, 8'd0, 8'd0};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(FixElem::arr[0] < 5, 1);
        `checkd(FixElem::arr[2] > 250, 1);
        foreach (h.a[i]) `checkd(h.a[i].v < 9, 1);
      end
    end

    // Of a fixed-size array, the holder having no constraint
    begin
      automatic FixPlainHolder h = new;
      int randomize_result;
      repeat (8) begin
        FixElem::arr = '{8'd9, 8'd0, 8'd0};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(FixElem::arr[0] < 5, 1);
        `checkd(FixElem::arr[2] > 250, 1);
      end
    end

    // Of a dynamic array
    begin
      automatic DynHolder h = new;
      int randomize_result;
      repeat (8) begin
        DynElem::d = '{8'd0, 8'd0};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(DynElem::d.size(), 2);
        foreach (DynElem::d[i]) `checkd(DynElem::d[i] > 200, 1);
      end
    end

    // Of a queue
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q = '{8'd77};
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
      end
    end
    // Kept with its rand_mode off
    begin
      automatic ModeOwn mo = new;
      automatic ModeHolder mh = new;
      int randomize_result;
      mo.s.rand_mode(0);
      ModeOwn::s = '{8'd1, 8'd2, 8'd3};
      randomize_result = mo.randomize();
      `checkd(randomize_result, 1);
      `checkd(ModeOwn::s.size(), 3);
      `checkd(ModeOwn::s[2], 3);
      ModeOwn::s = '{8'd1, 8'd40};
      randomize_result = mo.randomize();
      `checkd(randomize_result, 0);
      `checkd(ModeOwn::s[1], 40);
      mh.m.q.rand_mode(0);
      ModeElem::q = '{8'd4, 8'd5};
      randomize_result = mh.randomize();
      `checkd(randomize_result, 1);
      `checkd(ModeElem::q[0], 4);
      `checkd(ModeElem::q[1], 5);
      ModeElem::q = '{8'd4, 8'd50};
      randomize_result = mh.randomize();
      `checkd(randomize_result, 0);
      `checkd(ModeElem::q[1], 50);
      mh.m.q.rand_mode(1);
      randomize_result = mh.randomize();
      `checkd(randomize_result, 1);
      `checkd(ModeElem::q.size(), 2);
      foreach (ModeElem::q[i]) `checkd(ModeElem::q[i] < 8'd20, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
