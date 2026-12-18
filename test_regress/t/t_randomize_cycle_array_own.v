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
// handles, which the constraints of the object randomized read, keep their own constraints on
// their arrays of objects, of a class in a cycle or not, which those constraints cannot apply
// to them (warned); and so do they where the object randomized is an object of such an array
// of the object randomized, whose objects' callbacks are then called once a successful call
// (IEEE 1800-2023 18.6.1) and the objects they hold randomized

typedef class Q;
typedef class SC;

class T;
  rand bit [4:0] z;
endclass

class RC;
  rand SC s;
  rand bit [4:0] x;
endclass

class SC;
  rand RC r;
  rand bit [3:0] y;
endclass

class P;
  rand Q q;
  rand bit [3:0] v;
  rand T ta[2];
  rand RC rc[2];
  int pres;
  int posts;
  constraint c {
    foreach (ta[i]) ta[i].z < 5'd20;
    foreach (rc[i]) rc[i].x < 5'd20;
  }
  function new();
    foreach (ta[i]) ta[i] = new;
    foreach (rc[i]) begin
      rc[i] = new;
      rc[i].s = new;
      rc[i].s.r = rc[i];
    end
  endfunction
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
  int posts;
  constraint c_w {w < 8'd200;}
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

class Top;
  rand P arr[2];
  constraint c {foreach (arr[i]) arr[i].v != 4'd3;}
  function new();
    foreach (arr[i]) arr[i] = newPair();
  endfunction
endclass

class Hold;
  rand P arr[2];
  rand bit [3:0] k;
  constraint c {foreach (arr[i]) arr[i].v != 4'd3;}
  function new();
    foreach (arr[i]) arr[i] = newPair();
  endfunction
endclass

class Outer;
  rand Hold hs[2];
  constraint c {foreach (hs[i]) hs[i].k < 4'd9;}
  function new();
    foreach (hs[i]) hs[i] = new;
  endfunction
endclass

module t;
  function automatic void check(P p);
    `checkd(p.pres, 1);
    `checkd(p.posts, 1);
    `checkd(p.q.posts, 1);
    `checkd(p.q.w < 8'd200, 1'b1);
    foreach (p.ta[i]) `checkd(p.ta[i].z < 5'd20, 1'b1);
    foreach (p.rc[i]) `checkd(p.rc[i].x < 5'd20, 1'b1);
  endfunction
  function automatic void clear(P p);
    p.pres = 0;
    p.posts = 0;
    p.q.posts = 0;
  endfunction

  function automatic void unlink(P p);
    p.q.p = null;
    foreach (p.rc[i]) p.rc[i].s.r = null;
  endfunction

  initial begin
    Top top;
    Outer o;
    int res;
    int moved;
    int movedw;
    bit [4:0] z;
    bit [7:0] w;
    top = new;
    o = new;
    moved = 0;
    movedw = 0;
    repeat (10) begin
      z = top.arr[1].ta[1].z;
      foreach (top.arr[i]) clear(top.arr[i]);
      res = top.randomize();
      `checkd(res, 1);
      foreach (top.arr[i]) begin
        `checkd(top.arr[i].v != 4'd3, 1'b1);
        check(top.arr[i]);
      end
      if (top.arr[1].ta[1].z != z) ++moved;
      w = o.hs[1].arr[1].q.w;
      foreach (o.hs[i]) foreach (o.hs[i].arr[j]) clear(o.hs[i].arr[j]);
      res = o.randomize();
      `checkd(res, 1);
      foreach (o.hs[i]) foreach (o.hs[i].arr[j]) check(o.hs[i].arr[j]);
      if (o.hs[1].arr[1].q.w != w) ++movedw;
    end
    `checkd(moved > 5, 1'b1);
    `checkd(movedw > 5, 1'b1);
    // Break the cycles, so that their objects are freed and runtime leak checking stays clean
    foreach (top.arr[i]) unlink(top.arr[i]);
    foreach (o.hs[i]) foreach (o.hs[i].arr[j]) unlink(o.hs[i].arr[j]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
