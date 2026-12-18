// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of an array of rand class handles whose class is in a cycle of rand class
// handles, held by the objects of an array of the object randomized whose constraints read
// those, and the objects they hold around the cycle, have their post_randomize() called once a
// successful call (IEEE 1800-2023 18.6.1) and are randomized, where the constraints of the
// class holding the array do not read it, and where those of the object randomized do

typedef class Q;

class P;
  rand Q q;
  rand bit [3:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class Q;
  rand P p;
  rand bit [7:0] w;
  int pres;
  int posts;
  constraint c_w {w < 8'd200;}
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

function automatic P newPair();
  P p = new;
  p.q = new;
  p.q.p = p;
  return p;
endfunction

class Hold;
  rand P arr[2];
  rand P dyn[];
  rand bit [3:0] k;
  function new();
    foreach (arr[i]) arr[i] = newPair();
    dyn = new[2];
    foreach (dyn[i]) dyn[i] = newPair();
  endfunction
endclass

// Reads only the objects of its array
class Outer;
  rand Hold hs[2];
  constraint c {foreach (hs[i]) hs[i].k < 4'd9;}
  function new();
    foreach (hs[i]) hs[i] = new;
  endfunction
endclass

// Reads the objects of their arrays too
class DeepOuter;
  rand Hold hs[2];
  constraint c {
    foreach (hs[i]) {
      hs[i].k < 4'd9;
      foreach (hs[i].arr[j]) hs[i].arr[j].v != 4'd7;
    }
  }
  function new();
    foreach (hs[i]) hs[i] = new;
  endfunction
endclass

module t;
  function automatic void clear(P p);
    p.pres = 0;
    p.posts = 0;
    p.q.pres = 0;
    p.q.posts = 0;
  endfunction
  function automatic void check(P p);
    `checkd(p.pres, 1);
    `checkd(p.posts, 1);
    `checkd(p.q.pres, 1);
    `checkd(p.q.posts, 1);
    `checkd(p.q.w < 8'd200, 1'b1);
  endfunction

  initial begin
    Outer o;
    DeepOuter d;
    int res;
    int moved;
    int movedd;
    bit [7:0] w;
    bit [7:0] wd;
    o = new;
    d = new;
    moved = 0;
    movedd = 0;
    repeat (10) begin
      w = o.hs[1].dyn[1].q.w;
      foreach (o.hs[i]) begin
        foreach (o.hs[i].arr[j]) clear(o.hs[i].arr[j]);
        foreach (o.hs[i].dyn[j]) clear(o.hs[i].dyn[j]);
      end
      res = o.randomize();
      `checkd(res, 1);
      foreach (o.hs[i]) begin
        foreach (o.hs[i].arr[j]) check(o.hs[i].arr[j]);
        foreach (o.hs[i].dyn[j]) check(o.hs[i].dyn[j]);
      end
      if (o.hs[1].dyn[1].q.w != w) ++moved;
      wd = d.hs[1].arr[1].q.w;
      foreach (d.hs[i]) foreach (d.hs[i].arr[j]) clear(d.hs[i].arr[j]);
      res = d.randomize();
      `checkd(res, 1);
      foreach (d.hs[i]) begin
        foreach (d.hs[i].arr[j]) begin
          check(d.hs[i].arr[j]);
          `checkd(d.hs[i].arr[j].v != 4'd7, 1'b1);
        end
      end
      if (d.hs[1].arr[1].q.w != wd) ++movedd;
    end
    `checkd(moved > 5, 1'b1);
    `checkd(movedd > 5, 1'b1);
    // Break the cycles, so that their objects are freed and runtime leak checking stays clean
    foreach (o.hs[i]) begin
      foreach (o.hs[i].arr[j]) o.hs[i].arr[j].q.p = null;
      foreach (o.hs[i].dyn[j]) o.hs[i].dyn[j].q.p = null;
    end
    foreach (d.hs[i]) begin
      foreach (d.hs[i].arr[j]) d.hs[i].arr[j].q.p = null;
      foreach (d.hs[i].dyn[j]) d.hs[i].dyn[j].q.p = null;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
