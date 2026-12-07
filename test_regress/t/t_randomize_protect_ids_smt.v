// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under --protect-ids, variables named as solver reserved words, theory symbols, sorts or
// literal heads are named in the solver's strings only as protected, and associative arrays so
// named are read by a random key

class Item;
  rand bit [7:0] select;
  rand bit [7:0] store;
  rand bit [7:0] ite;
  rand bit [7:0] bvadd;
  rand bit [7:0] Int;
  rand bit [7:0] Array;
  rand bit [7:0] Bool;
  rand bit [7:0] bv5;
  rand bit [7:0] distinct[3];
  constraint c {
    select == 8'd20;
    store == select + 1;
    ite == store + 1;
    bvadd == ite + 1;
    Int == bvadd + 1;
    Array == Int + 1;
    Bool == Array + 1;
    bv5 == Bool + 1;
    unique {distinct};
    foreach (distinct[i]) distinct[i] < 8'd3;
  }
endclass

class Keyed;
  rand int select[int];
  rand int store[int];
  rand int k;
  function new();
    select[1] = 0;
    select[2] = 0;
    store[1] = 0;
    store[2] = 0;
  endfunction
  constraint c {
    k inside {1, 2};
    select[k] == 42;
    store[k] == select[k] + 1;
    foreach (select[i]) select[i] inside {[0 : 50]};
    foreach (store[i]) store[i] inside {[0 : 50]};
  }
endclass

module t;
  initial begin
    automatic Item it = new;
    automatic Keyed keyed = new;
    int randomize_result;
    randomize_result = it.randomize();
    `checkd(randomize_result, 1)
    `checkd(it.bv5, 27)
    `checkd(it.distinct[0] != it.distinct[1] && it.distinct[0] != it.distinct[2]
            && it.distinct[1] != it.distinct[2], 1'b1)
    randomize_result = keyed.randomize();
    `checkd(randomize_result, 1)
    `checkd(keyed.select[keyed.k], 42)
    `checkd(keyed.store[keyed.k], 43)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
