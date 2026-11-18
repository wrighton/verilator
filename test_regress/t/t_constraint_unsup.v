// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Antmicro
// SPDX-License-Identifier: CC0-1.0

class Packet;
  rand real x;
  constraint cons { x + 1.0 > 0.0; }
endclass

class Wildcard;
  rand int w[*];
  constraint c { w[3] == 5; }
endclass

class RandIndexElem;
  rand bit [6:0] v;
endclass

class RandIndexObject;
  rand RandIndexElem items[3];
  rand RandIndexElem ditems[];
  rand RandIndexElem qitems[$];
  rand RandIndexElem rows[$][2];
  rand int unsigned k;
  constraint c_index {
    k < 3;
    items[k].v == 7'd5;
    ditems[k].v == 7'd6;
    qitems[k].v == 7'd7;
    rows[k][0].v == 7'd8;
  }
  function new();
    foreach (items[i]) items[i] = new;
    ditems = new[3];
    foreach (ditems[i]) ditems[i] = new;
    repeat (3) qitems.push_back(null);
    foreach (qitems[i]) qitems[i] = new;
    rows = '{'{null, null}, '{null, null}};
    foreach (rows[i, j]) rows[i][j] = new;
  endfunction
endclass

module t;
  Packet p;
  Wildcard w;
  initial begin
    p = new;
    w = new;
    void'(p.randomize());
    void'(w.randomize());
    begin
      automatic RandIndexObject o = new;
      void'(o.randomize());
    end
  end
endmodule
