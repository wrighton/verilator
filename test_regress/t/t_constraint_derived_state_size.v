// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of an array not rand is a state value (IEEE 1800-2023 18.4)

// An object of a derived class is solved with its own constraints through a rand class handle of
// its base class that a global constraint reads. They read the size of a queue, a dynamic array,
// an associative array, an element of an array, the result of an array method or a function, and
// a queue through a class handle, also one declared rand.
typedef bit [3:0] queue_t[$];

class Box;
  bit [3:0] sq[$];
  rand bit [3:0] rq[$];
endclass

class Base;
  rand bit [7:0] v;
  constraint c_v {v < 100;}
endclass

class Derived extends Base;
  rand int nq;
  rand int nd;
  rand int na;
  rand int ne;
  rand int nu;
  rand int nr;
  rand int nk;
  rand int nf;
  bit [3:0] sq[$];
  bit [3:0] sd[];
  int sa[int];
  bit [3:0] st[2][$];
  Box bx;
  // Each size is a term of an equality, not a condition
  constraint c_sizes {
    nq == sq.size() + 10;
    nd == 40 - sd.size();
    na == 3 * sa.size();
    ne == st[1].size() + 20;
    nu == sq.unique().size() + 30;
    nr == bx.sq.size() + 50;
  }
  constraint c_rref {nk == bx.rq.size() + 60;}
  constraint c_func {nf == get_sq().size() + 5;}
  function new;
    bx = new;
  endfunction
  function queue_t get_sq();
    return sq;
  endfunction
endclass

class Holder;
  rand Base h;
  constraint c_o {h.v != 3;}
endclass

// A rand array is sized by the size of a state array beside it.
class Mixed;
  rand bit [7:0] r[];
  int s[$];
  constraint c_size {r.size() == s.size() + 1;}
endclass

class MixedOuter;
  rand Mixed m;
  constraint c_o {m.r.size() < 6;}
  function new;
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder s = new;
    automatic Derived p = new;
    int ok;
    s.h = p;
    repeat (100) begin
      ok = s.randomize();
      `checkd(ok, 1);
      `checkd(p.v < 100 && p.v != 3, 1'b1);
      `checkd(p.nq, 10);
      `checkd(p.nd, 40);
      `checkd(p.na, 0);
      `checkd(p.ne, 20);
      `checkd(p.nu, 30);
      `checkd(p.nr, 50);
      `checkd(p.nk, 60);
      `checkd(p.nf, 5);
    end
    p.sq = '{4, 4, 9};
    p.sd = new[5];
    p.sa[7] = 1;
    p.sa[11] = 2;
    p.st[1] = '{1, 2, 3, 4};
    p.bx.sq = '{6};
    p.bx.rq = '{1, 2};
    repeat (100) begin
      ok = s.randomize();
      `checkd(ok, 1);
      `checkd(p.v < 100 && p.v != 3, 1'b1);
      `checkd(p.nq, 13);
      `checkd(p.nd, 35);
      `checkd(p.na, 6);
      `checkd(p.ne, 24);
      `checkd(p.nu, 32);
      `checkd(p.nr, 51);
      `checkd(p.nk, 62);
      `checkd(p.nf, 8);
      `checkd(p.bx.rq.size(), 2);
    end
  end

  initial begin
    automatic MixedOuter mh = new;
    int ok;
    mh.m.s = '{7, 8, 9};
    repeat (20) begin
      ok = mh.randomize();
      `checkd(ok, 1);
      `checkd(mh.m.r.size(), 4);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
