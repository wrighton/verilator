// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Each successful randomize() of obj meets the comparison holds
`define never_violated(obj, holds) begin \
  automatic int bad = 0; \
  repeat (12) if (obj.randomize() != 0 && !(holds)) ++bad; \
  `checkd(bad, 0); \
end
// verilog_format: on

// A class handle a function or a method returns for a random argument is compared once the
// argument is solved (IEEE 1800-2023 18.5.11); one a method of an object a random index
// selects returns makes randomize() return 0. Either way randomize() never returns 1 with
// such a comparison not met. A function of a state argument is compared as state.
class Item;
  int v;
  Item arr[4];
  function Item get();
    return this;
  endfunction
  function Item at(bit [1:0] x);
    return arr[x];
  endfunction
  function Item self(bit [1:0] x);
    return this;
  endfunction
endclass

class Func;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  function Item f(bit [1:0] x);
    return a[x];
  endfunction
  constraint c {f(k) == h;}
endclass

class Method;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  constraint c {a[k].get() == h;}
endclass

class MethodArg;
  Item a[4];
  Item h;
  bit [1:0] ks;
  rand bit [1:0] k;
  constraint c {a[ks].at(k) == h;}
endclass

class SelfMethodArg;
  Item h;
  rand bit [1:0] k;
  constraint c {h.at(k) == h;}
endclass

class ResultMember;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  // Every item's arr[0] is a[0], and none's arr[1] is h
  constraint c {a[2].at(k).arr[0] == a[0];}
  constraint d {a[2].at(k).arr[1] == h;}
endclass

class IgnoredArg;
  Item a[4];
  Item h;
  bit [1:0] ks;
  rand bit [1:0] k;
  constraint c {
    a[ks].self(k) == h;
    h.self(k) == h;
    k != 2;
  }
endclass

class StateArg;
  Item a[4];
  Item h;
  bit [1:0] ks;
  rand bit [3:0] x;
  function Item f(bit [1:0] y);
    return a[y];
  endfunction
  constraint c {
    f(ks) == h;
    a[ks].get() == h;
    x == 4'd9;
  }
endclass

module t;
  initial begin
    automatic Func fn = new;
    automatic Method me = new;
    automatic MethodArg ma = new;
    automatic SelfMethodArg sm = new;
    automatic ResultMember rm = new;
    automatic IgnoredArg ia = new;
    automatic StateArg sa = new;
    int ok;

    fn.h = new;
    fn.a[2] = fn.h;
    fn.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(fn, fn.a[fn.k] == fn.h)

    foreach (me.a[i]) me.a[i] = new;
    me.h = me.a[2];
    me.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(me, me.a[me.k] == me.h)

    foreach (ma.a[i]) ma.a[i] = new;
    foreach (ma.a[1].arr[i]) ma.a[1].arr[i] = new;
    ma.ks = 1;
    ma.h = ma.a[1].arr[2];
    ma.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(ma, ma.a[ma.ks].at(ma.k) == ma.h)
    ok = ma.randomize() with {k == 2;};
    `checkd(ok, 1);
    ok = ma.randomize() with {k == 1;};
    `checkd(ok, 0);

    sm.h = new;
    foreach (sm.h.arr[i]) sm.h.arr[i] = new;
    sm.h.arr[2] = sm.h;
    sm.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(sm, sm.h.at(sm.k) == sm.h)
    ok = sm.randomize() with {k == 2;};
    `checkd(ok, 1);
    `checkd(sm.k, 2'd2);

    foreach (rm.a[i]) rm.a[i] = new;
    foreach (rm.a[i]) foreach (rm.a[j]) rm.a[i].arr[j] = rm.a[j];
    rm.h = new;
    rm.d.constraint_mode(0);
    repeat (12) begin
      ok = rm.randomize();
      `checkd(ok, 1);
    end
    rm.d.constraint_mode(1);
    ok = rm.randomize();
    `checkd(ok, 0);

    foreach (ia.a[i]) ia.a[i] = new;
    ia.ks = 3;
    ia.h = ia.a[3];
    repeat (12) begin
      ok = ia.randomize();
      `checkd(ok, 1);
      `checkd(ia.k != 2'd2, 1'b1);
    end

    foreach (sa.a[i]) sa.a[i] = new;
    sa.h = sa.a[2];
    sa.ks = 2;
    ok = sa.randomize();
    `checkd(ok, 1);
    `checkd(sa.x, 4'd9);
    sa.ks = 1;
    ok = sa.randomize();
    `checkd(ok, 0);

    // The handles of objects that hold each other are cleared, so no object is left
    sm.h.arr[2] = null;
    foreach (rm.a[i]) foreach (rm.a[j]) rm.a[i].arr[j] = null;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
