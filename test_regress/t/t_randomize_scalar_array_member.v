// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Arrays of objects merged into the solve of the object holding them (IEEE 1800-2023 18.5.9),
// selected at known indices by the holder's constraints too, declared element by element there

class Inner;
  rand int unsigned quota[4];
  rand int extra[4];
  rand bit [7:0] grid[3][5];
  rand bit [1023:0] wide[6];  // Elements wider than 64 bits
  rand bit [7:0] red[4];  // Reduced, by the object and through its handle
  constraint c_extra {foreach (extra[i]) extra[i] inside {[20 : 40]};}
  constraint c_grid {foreach (grid[i, j]) grid[i][j] < 8'd100;}
  constraint c_quota {foreach (quota[i]) soft quota[i] == 32;}
  constraint c_red {
    foreach (red[i]) red[i] < 8'd16;
    red.sum() with (int'(item)) == 30;
  }
  function void check;
    foreach (extra[i]) `check_range(extra[i], 20, 40)
    foreach (grid[i, j]) if (grid[i][j] >= 8'd100) `stop;
  endfunction
endclass

// A derived class with constraints of its own makes the objects of Inner merge into the
// solve of the object holding them
class InnerX extends Inner;
  constraint c_first {extra[0] > 25;}
endclass

class Holder;
  rand Inner m_in;
  rand Inner m_alias;  // The same object as m_in, or null
  rand int unsigned base[4];
  constraint c_base {
    foreach (base[i]) base[i] < 100;
    foreach (m_in.quota[i]) m_in.quota[i] == base[i] * 4;
    m_in.grid[1][2] > 50;
    foreach (m_in.wide[q]) m_in.wide[q] == 1024'(q + 1) << 1000;
    m_in.red.xor() == 8'h0a;
    m_in.red.or() with (item & 8'h08) == 8'h08;
  }
  function new;
    m_in = new;
  endfunction
endclass

// One object through two handles, its array selected through both
class HolderAlias;
  rand Inner a;
  rand Inner b;
  rand int unsigned base[4];
  constraint c_base {
    foreach (base[i]) base[i] < 40;
    foreach (a.quota[i]) a.quota[i] == base[i] * 4;
    b.quota[1] > 10;
    a.extra[0] + b.extra[1] < 70;
    a.grid[1][1] == 8'd5;
    b.grid[2][0] == 8'd6;
  }
endclass

// Through a null handle, no solution (IEEE 1800-2023 18.5.12)
class NullOne;
  rand Inner m_in;
  rand int x;
  constraint c {
    m_in.extra[0] == 25;
    x < 10;
  }
endclass

// Held through two levels of merged objects
class Outer;
  rand Holder m_holder = new;
  rand int unsigned total;
  constraint c_total {total == m_holder.base[0] + m_holder.base[1];}
endclass

// Arrays of two dimensions and one, the elements bound to each other
class SubQ;
  rand bit [7:0] q[3];
  rand bit [3:0] size;
  constraint c_size { size >= 2 && size <= 6; }
endclass

class Cls;
  rand SubQ sub;
  rand bit [7:0] m[3][2];
  rand bit sel;
  constraint c {
    foreach (sub.q[i]) {
      if (sel) {
        sub.q[i] >= 10 && sub.q[i] <= 20;
      } else {
        sub.q[i] >= 200 && sub.q[i] <= 210;
      }
      m[i][1] == sub.q[i] + 8'(sub.size);
    }
  }
  function new;
    sub = new;
  endfunction
  function void check();
    `checkd(sub.size >= 2 && sub.size <= 6, 1);
    foreach (sub.q[i]) begin
      if (sel) `checkd(sub.q[i] >= 10 && sub.q[i] <= 20, 1)
      else `checkd(sub.q[i] >= 200 && sub.q[i] <= 210, 1)
      `checkd(m[i][1], sub.q[i] + 8'(sub.size));
    end
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Holder hx = new;
    automatic Outer o = new;
    automatic InnerX x = new;
    hx.m_in = x;
    for (int n = 0; n < 40; ++n) begin
      if (h.randomize() != 1) `stop;
      h.m_in.check();
      foreach (h.base[i]) `check_range(h.m_in.quota[i], h.base[i] * 4, h.base[i] * 4)
      `check_range(h.m_in.grid[1][2], 51, 99)
      foreach (h.m_in.wide[q]) if (h.m_in.wide[q] != 1024'(q + 1) << 1000) `stop;
      `check_range(int'(h.m_in.red[0]) + int'(h.m_in.red[1]) + int'(h.m_in.red[2]) + int'(h.m_in.red[3]), 30, 30)
      `check_range(h.m_in.red[0] ^ h.m_in.red[1] ^ h.m_in.red[2] ^ h.m_in.red[3], 8'h0a, 8'h0a)
      `check_range((h.m_in.red[0] | h.m_in.red[1] | h.m_in.red[2] | h.m_in.red[3]) & 8'h08, 8, 8)
      if (hx.randomize() != 1) `stop;
      x.check();
      `check_range(x.extra[0], 26, 40)
      if (o.randomize() != 1) `stop;
      o.m_holder.m_in.check();
      `check_range(o.total, o.m_holder.base[0] + o.m_holder.base[1], o.m_holder.base[0] + o.m_holder.base[1])
    end
    // One object through two handles
    h.m_alias = h.m_in;
    for (int n = 0; n < 10; ++n) begin
      if (h.randomize() != 1) `stop;
      h.m_in.check();
      foreach (h.base[i]) `check_range(h.m_in.quota[i], h.base[i] * 4, h.base[i] * 4)
    end
    begin
      automatic HolderAlias ha = new;
      automatic Inner shared = new;
      ha.a = shared;
      ha.b = shared;
      for (int n = 0; n < 10; ++n) begin
        if (ha.randomize() != 1) `stop;
        shared.check();
        foreach (ha.base[i]) `check_range(shared.quota[i], ha.base[i] * 4, ha.base[i] * 4)
        `check_range(shared.quota[1], 11, 156)
        `check_range(shared.extra[0] + shared.extra[1], 40, 69)
        `check_range(shared.grid[1][1], 5, 5)
        `check_range(shared.grid[2][0], 6, 6)
      end
    end
    begin
      automatic NullOne nl = new;
      if (nl.randomize() != 0) `stop;
    end
    begin
      automatic Cls c = new;
      automatic int ok;
      automatic int seen[2] = '{0, 0};
      for (int n = 0; n < 40; n++) begin
        ok = c.randomize();
        `checkd(ok, 1);
        c.check();
        seen[c.sel]++;
      end
      `checkd(seen[0] > 0 && seen[1] > 0, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
