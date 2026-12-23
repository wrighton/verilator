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

class Elem;
  rand bit [3:0] y;
endclass

class DisableRandIndex;
  rand bit idx;
  rand Elem elems[2];
  rand Elem dynElems[];
  constraint c_soft {
    soft elems[0].y == 4'h5;
    soft elems[1].y == 4'h6;
    soft dynElems[idx].y == 4'h7;
  }
  constraint c_disable {
    disable soft elems[idx].y;
    disable soft dynElems[idx].y;
  }
  function new();
    foreach (elems[i]) elems[i] = new;
    dynElems = new[2];
    foreach (dynElems[i]) dynElems[i] = new;
  endfunction
endclass

typedef struct {
  rand Elem h;
} holder_t;

class DisableStructHandle;
  rand holder_t holder;
  rand holder_t holders[2];
  constraint c_disable {
    disable soft holder.h.y;
    disable soft holders[1].h.y;
  }
  function new();
    holder.h = new;
    foreach (holders[i]) holders[i].h = new;
  endfunction
endclass

class RandIndexElem;
  rand bit [6:0] v;
endclass

class RandIndexObject;
  rand RandIndexElem rows[$][2];
  rand int unsigned k;
  constraint c_index {
    k < 3;
    rows[k][0].v == 7'd8;
  }
  function new();
    rows = '{'{null, null}, '{null, null}};
    foreach (rows[i, j]) rows[i][j] = new;
  endfunction
endclass

typedef bit [3:0] down_row_t[2:0];
class ReversedRows;
  rand bit [3:0] q[$][3];
  rand bit [3:0] d[][2:0];
  rand bit x;
  bit sel;
  constraint c_cond { if ((sel ? down_row_t'(q[0]) : d[0]) == d[0]) x == 1; }
endclass

class Rows;
  rand bit [6:0] values[2];
endclass

class StateOperands;
  rand RandIndexElem solved = new;
  RandIndexElem elem = solved;
  rand Rows held = new;
  Rows rows = held;
  rand bit [6:0] x;
  rand bit [62:0] wide;
  constraint c_real { x == 7'(int'(real'(elem.v) * 0.5)); }
  constraint c_dist { x dist { [0 : elem.v] := 1 }; }
  constraint c_wide_base { wide == 63'h1_0000_0001 ** x; }
  constraint c_element { x == 7'(int'(real'(rows.values[1]) * 0.5)); }
endclass

module t;
  Packet p;
  Wildcard w;
  DisableRandIndex d;
  DisableStructHandle s;

  initial begin
    p = new;
    w = new;
    void'(p.randomize());
    void'(w.randomize());
    d = new;
    void'(d.randomize());
    s = new;
    void'(s.randomize());
    begin
      automatic RandIndexObject o = new;
      void'(o.randomize());
    end
    begin
      automatic ReversedRows r = new;
      void'(r.randomize());
    end
    begin
      automatic StateOperands o = new;
      void'(o.randomize());
    end
  end
endmodule
