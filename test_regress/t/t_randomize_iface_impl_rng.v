// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Randomizing objects of classes implementing interface classes, through handles of those
// interface classes, of one, of two, and of a class extending one

interface class IA;
  pure virtual function int get();
endclass

interface class IB;
  pure virtual function int get2();
endclass

class One implements IA;
  rand bit [7:0] v;
  constraint c {v < 8'd50;}
  virtual function int get();
    return int'(v);
  endfunction
endclass

class Two implements IA, IB;
  rand bit [7:0] v;
  constraint c {v > 8'd200;}
  virtual function int get();
    return int'(v);
  endfunction
  virtual function int get2();
    return int'(v) + 1;
  endfunction
endclass

class Derived extends One;
  rand bit [7:0] w;
  constraint cw {w == v + 8'd1;}
endclass

class Holder;
  rand IA ia;
  rand IB ib;
endclass

module t;
  initial begin
    automatic One one = new;
    automatic Two two = new;
    automatic Derived derived = new;
    automatic Holder h = new;
    automatic IA ia;
    automatic string state;
    int randomize_result;
    int first;
    repeat (10) begin
      randomize_result = one.randomize();
      `checkd(randomize_result, 1);
      `checkd(one.get() < 50, 1);
      randomize_result = two.randomize();
      `checkd(randomize_result, 1);
      `checkd(two.get2() > 201, 1);
      randomize_result = derived.randomize();
      `checkd(randomize_result, 1);
      `checkd(derived.w, derived.v + 1);
      h.ia = derived;
      h.ib = two;
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.ia.get() < 50, 1);
      `checkd(h.ib.get2() > 201, 1);
    end
    // The RNG of an object reached by a handle of an interface class
    ia = two;
    state = ia.get_randstate();
    randomize_result = two.randomize();
    `checkd(randomize_result, 1);
    first = two.get();
    ia.set_randstate(state);
    randomize_result = two.randomize();
    `checkd(randomize_result, 1);
    `checkd(two.get(), first);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
