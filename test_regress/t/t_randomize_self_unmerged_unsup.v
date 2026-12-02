// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Classes whose objects reach objects of their own class, which cannot be merged into a solve

class Item;
  rand int v;
endclass

class HandleArray;
  rand HandleArray next;
  rand Item items[2];
endclass

class SmtName;
  rand SmtName next;
  rand int bvadd;
endclass

class Sized;
  rand int q[];
  constraint c {q.size() == 2;}
endclass

class ReachesSized;
  rand ReachesSized next;
  rand Sized sized;
endclass

module t;
  HandleArray ha = new;
  SmtName sn = new;
  ReachesSized rs = new;
  initial begin
    void'(ha.randomize());
    void'(sn.randomize());
    void'(rs.randomize());
  end
endmodule
