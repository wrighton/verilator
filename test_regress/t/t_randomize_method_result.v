// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() is a method of the object, so of the object an expression yields, also a method
// call (IEEE 1800-2023 18.6.1); the expression is evaluated once

typedef class Later;

class Knob;
  rand int x;
  rand int y;
  constraint c {
    x inside {[1 : 9]};
    y inside {[1 : 9]};
  }
  function Knob self();
    return this;
  endfunction
endclass

class Big extends Knob;
  rand int z;
  constraint cz {z inside {[100 : 109]};}
endclass

class Stat;
  rand int x;
  static rand int s;
  constraint c {
    x inside {[1 : 9]};
    s inside {[1 : 9]};
  }
endclass

class Holder;
  Knob k;
  Stat st = new;
  int calls;  // Calls of the methods returning an object
  function new();
    k = new;
  endfunction
  virtual function Knob get();
    ++calls;
    return k;
  endfunction
  function Knob pick(int n);
    calls += n;
    return k;
  endfunction
  function Knob none();
    ++calls;
    return null;
  endfunction
  function Holder me();
    return this;
  endfunction
  function Stat getStat();
    ++calls;
    return st;
  endfunction
  // Unqualified, in a method of the class
  function int fromInside();
    return get().randomize() with {x == 4;};
  endfunction
  function int fromThis();
    return this.get().randomize(x) with {x == 5;};
  endfunction
endclass

class Derived extends Holder;
  Big b;
  function new();
    super.new();
    b = new;
  endfunction
  virtual function Knob get();
    ++calls;
    return b;
  endfunction
  function int fromSuper();
    return super.get().randomize() with {x == 1;};
  endfunction
endclass

class Single;
  rand int x;
  rand int y;
  constraint c {x inside {[1 : 9]};}
  static int calls;
  static Single inst = new;
  static function Single get();
    ++calls;
    return inst;
  endfunction
endclass

class PHolder #(
    type T = Knob
);
  T k;
  int calls;
  function new();
    k = new;
  endfunction
  function T get();
    ++calls;
    return k;
  endfunction
endclass

class PBase #(
    int N = 1
);
  int base = N;
endclass

class KHolder extends PBase #(2);
  Knob k;
  int calls;
  function new();
    k = new;
  endfunction
  function Knob pick(int n);
    calls += n;
    return k;
  endfunction
endclass

// Calling a method of a class declared later
class Early;
  function int callLater(Later l);
    return l.get().self().randomize() with {x == 3;};
  endfunction
endclass

class Later;
  Knob k;
  int calls;
  function new();
    k = new;
  endfunction
  function Knob get();
    ++calls;
    return k;
  endfunction
endclass

Knob gk = new;
int gcalls;
function automatic Knob getk();
  ++gcalls;
  return gk;
endfunction

int cnt;
function automatic int nextIdx();
  ++cnt;
  return 1;
endfunction

module t;
  initial begin
    automatic Holder h = new;
    automatic Holder hb;
    automatic Derived d = new;
    automatic Knob ks[3];
    automatic Knob kn;
    automatic PHolder #(Knob) ph;
    automatic PHolder #(Big) pb;
    automatic KHolder kh;
    automatic Early e = new;
    automatic Later l = new;
    int randomize_result;

    // As reported
    if (!h.get().randomize()) `stop;
    `checkd(h.k.x inside {[1 : 9]}, 1);
    `checkd(h.calls, 1);

    // With constraints on the members of the object returned
    for (int lim = 1; lim < 9; ++lim) begin
      h.calls = 0;
      randomize_result = h.get().randomize() with {x > lim;};
      `checkd(randomize_result, 1);
      `checkd(h.k.x > lim, 1);
      `checkd(h.calls, 1);
    end

    // An argument list: only x is random, y is state
    h.k.y = 3;
    h.calls = 0;
    randomize_result = h.get().randomize(x);
    `checkd(randomize_result, 1);
    `checkd(h.k.x inside {[1 : 9]}, 1);
    `checkd(h.k.y, 3);
    `checkd(h.calls, 1);
    h.calls = 0;
    randomize_result = h.get().randomize(x) with {x > 6;};
    `checkd(randomize_result, 1);
    `checkd(h.k.x > 6, 1);
    `checkd(h.k.y, 3);
    `checkd(h.calls, 1);

    // A static member named, which the target does not select
    h.st.x = 3;
    h.calls = 0;
    randomize_result = h.getStat().randomize(s);
    `checkd(randomize_result, 1);
    `checkd(Stat::s inside {[1 : 9]}, 1);
    `checkd(h.calls, 1);
    randomize_result = h.getStat().randomize(Stat::s);
    `checkd(randomize_result, 1);
    `checkd(Stat::s inside {[1 : 9]}, 1);
    `checkd(h.calls, 2);

    // Checking the constraints only
    h.k.x = 5;
    h.calls = 0;
    randomize_result = h.get().randomize(null);
    `checkd(randomize_result, 1);
    `checkd(h.k.x, 5);
    `checkd(h.calls, 1);

    // Chained
    h.calls = 0;
    randomize_result = h.me().get().self().randomize() with {x == 3;};
    `checkd(randomize_result, 1);
    `checkd(h.k.x, 3);
    `checkd(h.calls, 1);

    // A method with arguments, evaluated once
    h.calls = 0;
    randomize_result = h.pick(2).randomize() with {x == 2;};
    `checkd(randomize_result, 1);
    `checkd(h.k.x, 2);
    `checkd(h.calls, 2);

    // A null object randomizes nothing and fails
    h.calls = 0;
    randomize_result = h.none().randomize();
    `checkd(randomize_result, 0);
    randomize_result = h.none().randomize() with {x == 1;};
    `checkd(randomize_result, 0);
    randomize_result = h.none().randomize(x);
    `checkd(randomize_result, 0);
    `checkd(h.calls, 3);
    randomize_result = kn.randomize(x);
    `checkd(randomize_result, 0);
    `checkd(h.k.x, 2);

    // Unqualified in the class, a virtual method overridden, and a function
    h.calls = 0;
    randomize_result = h.fromInside();
    `checkd(randomize_result, 1);
    `checkd(h.k.x, 4);
    `checkd(h.calls, 1);
    randomize_result = h.fromThis();
    `checkd(randomize_result, 1);
    `checkd(h.k.x, 5);
    `checkd(h.calls, 2);
    randomize_result = d.fromSuper();
    `checkd(randomize_result, 1);
    `checkd(d.k.x, 1);
    `checkd(d.calls, 1);
    hb = d;
    randomize_result = hb.get().randomize() with {x == 6;};
    `checkd(randomize_result, 1);
    `checkd(d.b.x, 6);
    `checkd(d.b.z inside {[100 : 109]}, 1);
    `checkd(d.calls, 2);
    randomize_result = getk().randomize() with {x == 7;};
    `checkd(randomize_result, 1);
    `checkd(gk.x, 7);
    `checkd(gcalls, 1);
    gk.y = 6;
    randomize_result = getk().randomize(x) with {x == 3;};
    `checkd(randomize_result, 1);
    `checkd(gk.x, 3);
    `checkd(gk.y, 6);
    `checkd(gcalls, 2);
    Single::inst.y = 5;
    randomize_result = Single::get().randomize(x);
    `checkd(randomize_result, 1);
    `checkd(Single::inst.x inside {[1 : 9]}, 1);
    `checkd(Single::inst.y, 5);
    `checkd(Single::calls, 1);

    // Of parameterized classes, and of a class declared later
    ph = new;
    randomize_result = ph.get().self().randomize() with {x == 5;};
    `checkd(randomize_result, 1);
    `checkd(ph.k.x, 5);
    `checkd(ph.calls, 1);
    pb = new;
    randomize_result = pb.get().randomize() with {z == 105;};
    `checkd(randomize_result, 1);
    `checkd(pb.k.z, 105);
    `checkd(pb.calls, 1);
    kh = new;
    kh.k.y = 4;
    randomize_result = kh.pick(3).randomize(x) with {x == 7;};
    `checkd(randomize_result, 1);
    `checkd(kh.k.x, 7);
    `checkd(kh.k.y, 4);
    `checkd(kh.calls, 3);
    randomize_result = e.callLater(l);
    `checkd(randomize_result, 1);
    `checkd(l.k.x, 3);
    `checkd(l.calls, 1);

    // An argument list on an object selected with side effects
    foreach (ks[n]) ks[n] = new;
    ks[1].y = 2;
    randomize_result = ks[nextIdx()].randomize(x);
    `checkd(randomize_result, 1);
    `checkd(cnt, 1);
    randomize_result = ks[nextIdx()].randomize(x) with {x == 8;};
    `checkd(randomize_result, 1);
    `checkd(cnt, 2);
    `checkd(ks[1].x, 8);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
