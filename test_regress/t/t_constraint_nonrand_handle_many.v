// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A constraint reading a rand member through a non-rand class handle that may hold the object
// of more rand class handles than are compared

class Cfg;
  rand bit [6:0] mode;
endclass

class Item;
  Cfg cfg;
  rand bit [6:0] m;
  constraint c {m == cfg.mode;}
endclass

class Seq;
  rand Item it;
  rand Cfg c0, c1, c2, c3, c4, c5, c6, c7, c8;
endclass

module t;
  Seq s;
  initial begin
    s = new;
    void'(s.randomize());
  end
endmodule
