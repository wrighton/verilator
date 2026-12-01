// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A class graph of many paths to the same classes, under a class merged as a derived class
// declares constraints, solved in one solve with the objects it holds (IEEE 1800-2023 18.5.8)

class Leaf;
  rand bit [7:0] x;
  constraint cl {x < 8'd200;}
endclass


class Node5;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    return n;
  endfunction
endclass

class Node4;
  rand Node5 h1;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    return n;
  endfunction
endclass

class Node3;
  rand Node4 h1;
  rand Node5 h2;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new;
    h2 = new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    return n;
  endfunction
endclass

class Node2;
  rand Node3 h1;
  rand Node4 h2;
  rand Node5 h3;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new;
    h2 = new;
    h3 = new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Node1;
  rand Node2 h1;
  rand Node3 h2;
  rand Node4 h3;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new;
    h2 = new;
    h3 = new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Base;
  rand bit [3:0] q;
  constraint cq {q < 4'd9;}
endclass

class Node0 extends Base;
  rand Node1 h1;
  rand Node2 h2;
  rand Node3 h3;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new;
    h2 = new;
    h3 = new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

module t;
  initial begin
    automatic Node0 root = new;
    automatic int result;
    repeat (4) begin
      result = root.randomize();
      `checkd(result, 1);
      `checkd(root.check(), 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
