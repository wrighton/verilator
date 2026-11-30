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

class QueueGuardHolder;
  rand QueueElem a[2];
  constraint k {foreach (a[i]) if (a[i] != null) a[i].v < 4'd9;}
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
    // With no objects the class's constraint is not in force, so the array is left
    begin
      automatic QueueGuardHolder h = new;
      int randomize_result;
      QueueElem::q = '{8'd77};
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(QueueElem::q.size(), 1);
      h.a[1] = new;
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(QueueElem::q.size(), 3);
      `checkd(h.a[1].v < 9, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
