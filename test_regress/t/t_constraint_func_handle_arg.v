// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A rand class handle passed to a function in a constraint: the rand members of its object
// are solved before the call, so the constraint holds for the values they are given
// (IEEE 1800-2023 18.5.11)

class Sub;
  rand bit [3:0] v;
endclass

class SubOwn;
  rand bit [3:0] v;
  constraint c_v {v > 4'd3;}
endclass

class SubArr;
  rand bit [3:0] a[3];
endclass

class SubDyn;
  rand bit [3:0] d[];
  constraint c_d {d.size() inside {[1 : 4]};}
endclass

class Inner;
  rand bit [4:0] w;
endclass

class Outer;
  rand Inner h;
  rand bit [2:0] k;
  function new();
    h = new;
  endfunction
endclass

// A function the solver can read
class Inlined;
  rand Sub s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(Sub h);
    return int'(h.v) + 1;
  endfunction
  constraint c {n == f(s);}
endclass

// A function called once the arguments are solved
class Called;
  rand Sub s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(Sub h);
    int r;
    r = int'(h.v);
    r += 1;
    return r;
  endfunction
  constraint c {n == f(s);}
endclass

// The object's own constraints hold too
class Own;
  rand SubOwn s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(SubOwn h);
    int r;
    r = int'(h.v);
    return r * 2;
  endfunction
  constraint c {n == f(s);}
endclass

// A handle selected through another
class Nested;
  rand Outer o;
  rand int n;
  function new();
    o = new;
  endfunction
  function int f(Inner i);
    int r;
    r = int'(i.w);
    return r + 7;
  endfunction
  constraint c {n == f(o.h);}
endclass

// An array member, solved before the call like an array argument
class Arr;
  rand SubArr s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(SubArr h);
    int r = 0;
    foreach (h.a[i]) r += int'(h.a[i]);
    return r;
  endfunction
  constraint c {n == f(s);}
endclass

// A dynamic array member, its size solved before the call too
class Dyn;
  rand SubDyn s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(SubDyn h);
    int r = 0;
    foreach (h.d[i]) r += int'(h.d[i]);
    return r * 8 + h.d.size();
  endfunction
  constraint c {n == f(s);}
endclass

// A call in randomize() with
class WithCall;
  rand Sub s;
  rand int n;
  function new();
    s = new;
  endfunction
  function int f(Sub h);
    int r;
    r = int'(h.v);
    return r + 2;
  endfunction
endclass

// A non-rand handle: its object is not randomized
class State;
  Sub s;
  rand int n;
  function new();
    s = new;
    s.v = 4'd9;
  endfunction
  function int f(Sub h);
    int r;
    r = int'(h.v);
    return r;
  endfunction
  constraint c {n == f(s);}
endclass

module t;
  initial begin
    Inlined inl;
    Called cal;
    Own own;
    Nested nst;
    State sta;
    WithCall wth;
    Arr arr;
    Dyn dyn;
    int ok;
    int sum;
    int seen_inl[int];
    int seen_cal[int];
    int seen_nst[int];
    int seen_arr[int];
    int seen_dyn[int];
    inl = new;
    cal = new;
    own = new;
    nst = new;
    sta = new;
    wth = new;
    arr = new;
    dyn = new;
    repeat (40) begin
      ok = inl.randomize();
      `checkd(ok, 1);
      `checkd(inl.n, int'(inl.s.v) + 1);
      seen_inl[int'(inl.s.v)] = 1;
      ok = cal.randomize();
      `checkd(ok, 1);
      `checkd(cal.n, int'(cal.s.v) + 1);
      seen_cal[int'(cal.s.v)] = 1;
      ok = own.randomize();
      `checkd(ok, 1);
      `checkd(own.n, int'(own.s.v) * 2);
      if (own.s.v <= 4'd3) `stop;
      ok = nst.randomize();
      `checkd(ok, 1);
      `checkd(nst.n, int'(nst.o.h.w) + 7);
      seen_nst[int'(nst.o.h.w)] = 1;
      ok = arr.randomize();
      `checkd(ok, 1);
      `checkd(arr.n, int'(arr.s.a[0]) + int'(arr.s.a[1]) + int'(arr.s.a[2]));
      seen_arr[arr.n] = 1;
      ok = dyn.randomize();
      `checkd(ok, 1);
      sum = 0;
      foreach (dyn.s.d[i]) sum += int'(dyn.s.d[i]);
      `checkd(dyn.n, sum * 8 + dyn.s.d.size());
      seen_dyn[dyn.s.d.size()] = 1;
      ok = sta.randomize();
      `checkd(ok, 1);
      `checkd(sta.n, 9);
      `checkd(sta.s.v, 4'd9);
      ok = wth.randomize() with {n == f(s);};
      `checkd(ok, 1);
      `checkd(wth.n, int'(wth.s.v) + 2);
    end
    // The arguments are random
    if (seen_inl.size() < 8) `stop;
    if (seen_cal.size() < 8) `stop;
    if (seen_nst.size() < 8) `stop;
    if (seen_arr.size() < 8) `stop;
    if (seen_dyn.size() < 3) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
