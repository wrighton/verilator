// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The object of a rand class handle in a rand unpacked struct is randomized with the object
// holding the struct (IEEE 1800-2023 18.4): a constraint reading a member through the handle,
// as 's.o.v', is solved with the object's own constraints (18.5.8), the object's other rand
// members are randomized, and its pre_randomize() and post_randomize() are called (18.6.2).
// Through a null handle randomize() fails (18.5.12).

class Obj;
  rand bit [7:0] v;
  rand bit [7:0] w;
  randc bit [1:0] r;
  rand bit [69:0] z;
  int pre_n;
  int post_n;
  constraint oc {v > 8'd100;}
  function void pre_randomize;
    ++pre_n;
  endfunction
  function void post_randomize;
    ++post_n;
  endfunction
endclass

typedef struct {
  rand bit [7:0] x;
  rand Obj o;
  rand Obj o2;
} s_t;

typedef struct {
  rand s_t t;
  rand bit [3:0] k;
} n_t;

class Holder;
  rand s_t s;
  rand bit [7:0] p;
  rand bit [7:0] q;
  rand bit [69:0] pz;
  constraint c {
    p == s.o.v;
    q == s.o2.v + 8'd1;
    s.o.z[69:60] == 10'h2a5;
    pz == s.o.z;
  }
  function new;
    s.o = new;
    s.o2 = new;
  endfunction
endclass

// A plain rand handle of the class too: the callbacks of its object are called once by its own
// randomize() call, whatever objects of the class a holder of the struct randomized before
class PlainHolder;
  rand Obj a;
  function new;
    a = new;
  endfunction
endclass

class Nested;
  rand n_t n;
  rand bit [7:0] p;
  constraint c {
    p == n.t.o.v;
    p < 8'd120;
  }
  function new;
    n.t.o = new;
  endfunction
endclass

// The struct's other member is constrained too
class FieldHolder;
  rand s_t s;
  rand bit [7:0] p;
  constraint c {
    p == s.o.v;
    s.x < 8'd3;
  }
  function new;
    s.o = new;
  endfunction
endclass

// Only inline constraints read the object
class Inline;
  rand s_t s;
  function new;
    s.o = new;
  endfunction
endclass

// Of two structs of one type, one read
class Two;
  rand s_t s1;
  rand s_t s2;
  rand bit [7:0] p;
  constraint c {p == s1.o.v;}
  function new;
    s1.o = new;
    s2.o = new;
  endfunction
endclass

class Base;
  rand s_t s;
  function new;
    s.o = new;
  endfunction
endclass

class Derived extends Base;
  rand bit [7:0] p;
  constraint c {p == s.o.v + 8'd1;}
endclass

class Gated;
  rand s_t s;
  rand bit [7:0] p;
  bit gate;
  constraint c {
    p == 8'd150;
    if (gate) s.o.v == p;
  }
endclass

class Cyclic;
  rand s_t s;
  rand bit [1:0] p;
  constraint c {p == s.o.r;}
  function new;
    s.o = new;
  endfunction
endclass

// rand_mode() of the struct, of a class none of whose members has its rand_mode() called
class Mo;
  rand bit [7:0] w;
  constraint cw {w > 8'd100;}
endclass

typedef struct {rand Mo m;} mo_t;

class ModeHolder;
  rand mo_t s;
  rand bit [7:0] p;
  constraint c {p == s.m.w;}
  function new;
    s.m = new;
  endfunction
endclass

// The object of a handle in a struct not declared rand, of a handle not declared rand, or through
// a struct member not declared rand, is not randomized: its members are state (IEEE 1800-2023
// 18.4)
typedef struct {
  Obj o;
  rand bit [7:0] x;
} so_t;

typedef struct {s_t t;} no_t;

class StateStruct;
  s_t s;
  rand bit [7:0] p;
  constraint c {p == s.o.v;}
  function new;
    s.o = new;
  endfunction
endclass

class StateHandle;
  rand so_t s;
  constraint c {s.x == s.o.v;}
  function new;
    s.o = new;
  endfunction
endclass

class StateMember;
  rand no_t n;
  rand bit [7:0] p;
  constraint c {p == n.t.o.v;}
  function new;
    n.t.o = new;
  endfunction
endclass

// A struct holding one handle solved with its holder and one randomized by its own call: the
// rand_mode() of the struct keeps both objects (IEEE 1800-2023 18.8)
typedef struct {
  rand Obj o;
  rand Obj u;
} mix_t;

class MixHolder;
  rand mix_t s;
  rand bit [7:0] p;
  constraint c {p == s.o.v;}
  function new;
    s.o = new;
    s.u = new;
  endfunction
endclass

// The object of a solved struct handle also reached through a plain rand handle: randomized
// once a call, so its randc member goes through each value once a cycle (IEEE 1800-2023 18.4.2)
class AliasHolder;
  rand Obj h;
  rand s_t s;
  rand bit [7:0] p;
  constraint c {p == s.o.v;}
  function new;
    h = new;
    s.o = h;
    s.o2 = new;
  endfunction
endclass

// Likewise with the plain handle read by the constraints too, in both orders
class AliasReadHolder;
  rand Obj h;
  rand s_t s;
  rand bit [7:0] p;
  rand bit [7:0] q;
  constraint c {
    p == s.o.v;
    q == h.v;
  }
  function new;
    h = new;
    s.o = h;
    s.o2 = new;
  endfunction
endclass

class ReadAliasHolder;
  rand s_t s;
  rand Obj h;
  rand bit [7:0] p;
  rand bit [7:0] q;
  constraint c {
    p == s.o.v;
    q == h.v;
  }
  function new;
    h = new;
    s.o = h;
    s.o2 = new;
  endfunction
endclass

module t;
  localparam int N = 20;
  initial begin
    automatic Holder h = new;
    automatic Nested nst = new;
    automatic FieldHolder fh = new;
    automatic Inline inl = new;
    automatic Two two = new;
    automatic Derived d = new;
    automatic Gated g = new;
    automatic Cyclic cy = new;
    automatic Holder hn = new;
    automatic PlainHolder ph = new;
    automatic ModeHolder mh = new;
    Obj objp;
    int ok;
    int changed;
    int seen[4];
    bit [7:0] prev;

    changed = 0;
    objp = h.s.o;
    repeat (N) begin
      prev = h.s.o.w;
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.p, h.s.o.v);
      `checkd(h.q, h.s.o2.v + 8'd1);
      `checkd(h.s.o.v > 100, 1'b1);
      `checkd(h.s.o2.v > 100, 1'b1);
      `checkd(h.s.o == objp, 1'b1);
      `checkh(h.pz, h.s.o.z);
      `checkh(h.s.o.z[69:60], 10'h2a5);
      changed += int'(h.s.o.w != prev);
    end
    `checkd(changed > N / 2, 1'b1);
    `checkd(h.s.o.pre_n, N);
    `checkd(h.s.o.post_n, N);
    ok = ph.randomize();
    `checkd(ok, 1);
    `checkd(ph.a.pre_n, 1);
    `checkd(ph.a.post_n, 1);

    repeat (N) begin
      ok = nst.randomize();
      `checkd(ok, 1);
      `checkd(nst.p, nst.n.t.o.v);
      `checkd(nst.p > 100 && nst.p < 120, 1'b1);
    end

    repeat (N) begin
      ok = fh.randomize();
      `checkd(ok, 1);
      `checkd(fh.p, fh.s.o.v);
      `checkd(fh.s.o.v > 100, 1'b1);
      `checkd(fh.s.x < 3, 1'b1);
    end

    repeat (N) begin
      ok = inl.randomize() with {s.o.v == 8'd150;};
      `checkd(ok, 1);
      `checkd(inl.s.o.v, 150);
    end
    // Against the object's own constraint
    inl.s.o.v = 8'd200;
    ok = inl.randomize() with {s.o.v == 8'd50;};
    `checkd(ok, 0);
    `checkd(inl.s.o.v, 200);

    repeat (N) begin
      ok = two.randomize();
      `checkd(ok, 1);
      `checkd(two.p, two.s1.o.v);
      `checkd(two.s2.o.v > 100, 1'b1);
    end

    repeat (N) begin
      ok = d.randomize();
      `checkd(ok, 1);
      `checkd(d.p, d.s.o.v + 8'd1);
      `checkd(d.s.o.v > 100, 1'b1);
    end

    begin
      automatic MixHolder mix = new;
      mix.s.o.v = 8'd150;
      mix.s.o.w = 8'd9;
      mix.s.u.v = 8'd7;
      mix.s.rand_mode(0);
      repeat (4) begin
        ok = mix.randomize();
        `checkd(ok, 1);
        `checkd(mix.p, 150);
        `checkd(mix.s.o.v, 150);
        `checkd(mix.s.o.w, 9);
        `checkd(mix.s.u.v, 7);
        `checkd(mix.s.o.pre_n, 0);
        `checkd(mix.s.u.pre_n, 0);
      end
      mix.s.rand_mode(1);
      for (int i = 1; i <= 4; ++i) begin
        ok = mix.randomize();
        `checkd(ok, 1);
        `checkd(mix.p, mix.s.o.v);
        `checkd(mix.s.o.v > 100, 1'b1);
        `checkd(mix.s.u.v > 100, 1'b1);
        `checkd(mix.s.o.pre_n, i);
        `checkd(mix.s.o.post_n, i);
        `checkd(mix.s.u.pre_n, i);
      end
    end

    // rand_mode of the member, of the struct, and randomize() arguments keep the value
    h.s.o.v.rand_mode(0);
    h.s.o.v = 8'd200;
    repeat (4) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.p, 200);
      `checkd(h.s.o.v, 200);
    end
    h.s.o.v.rand_mode(1);
    h.s.rand_mode(0);
    repeat (4) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.p, 200);
      `checkd(h.s.o.v, 200);
    end
    h.s.rand_mode(1);
    repeat (4) begin
      ok = h.randomize(p);
      `checkd(ok, 1);
      `checkd(h.p, 200);
      `checkd(h.s.o.v, 200);
    end
    // constraint_mode of the object's constraint
    h.s.o.oc.constraint_mode(0);
    h.s.o.v = 8'd0;
    changed = 0;
    repeat (N * 2) begin
      ok = h.randomize();
      `checkd(ok, 1);
      changed += int'(h.s.o.v <= 100);
    end
    `checkd(changed > 0, 1'b1);
    h.s.o.oc.constraint_mode(1);

    g.s.o = new;
    g.s.o.v = 8'd5;
    g.gate = 1'b0;
    ok = g.randomize();
    `checkd(ok, 1);
    `checkd(g.s.o.v > 100, 1'b1);
    g.gate = 1'b1;
    repeat (4) begin
      ok = g.randomize();
      `checkd(ok, 1);
      `checkd(g.s.o.v, 150);
    end

    foreach (seen[i]) seen[i] = 0;
    repeat (8) begin
      ok = cy.randomize();
      `checkd(ok, 1);
      `checkd(cy.p, cy.s.o.r);
      ++seen[cy.p];
    end
    foreach (seen[i]) `checkd(seen[i], 2);

    mh.s.m.w = 8'd5;
    mh.s.rand_mode(0);
    repeat (4) begin
      ok = mh.randomize();
      `checkd(ok, 1);
      `checkd(mh.s.m.w, 5);
      `checkd(mh.p, 5);
    end
    mh.s.rand_mode(1);
    repeat (4) begin
      ok = mh.randomize();
      `checkd(ok, 1);
      `checkd(mh.s.m.w > 100, 1'b1);
      `checkd(mh.p, mh.s.m.w);
    end

    begin
      automatic StateStruct ss = new;
      automatic StateHandle sh = new;
      automatic StateMember sm = new;
      ss.s.o.v = 8'd7;
      ss.s.o.w = 8'd3;
      ok = ss.randomize();
      `checkd(ok, 1);
      `checkd(ss.s.o.v, 7);
      `checkd(ss.s.o.w, 3);
      `checkd(ss.p, 7);
      sh.s.o.v = 8'd9;
      sh.s.o.w = 8'd3;
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(sh.s.o.v, 9);
      `checkd(sh.s.o.w, 3);
      `checkd(sh.s.x, 9);
      sm.n.t.o.v = 8'd11;
      sm.n.t.o.w = 8'd3;
      ok = sm.randomize();
      `checkd(ok, 1);
      `checkd(sm.n.t.o.v, 11);
      `checkd(sm.n.t.o.w, 3);
      `checkd(sm.p, 11);
    end

    begin
      automatic AliasHolder ah = new;
      automatic AliasReadHolder arh = new;
      automatic ReadAliasHolder rah = new;
      repeat (16) begin
        automatic bit [3:0] cycle = '0;
        automatic bit [3:0] readCycle = '0;
        automatic bit [3:0] orderCycle = '0;
        repeat (4) begin
          ok = ah.randomize();
          `checkd(ok, 1);
          `checkd(ah.p, ah.s.o.v);
          `checkd(ah.s.o.v > 100, 1'b1);
          cycle[ah.h.r] = 1'b1;
          ok = arh.randomize();
          `checkd(ok, 1);
          `checkd(arh.p, arh.s.o.v);
          `checkd(arh.q, arh.h.v);
          readCycle[arh.h.r] = 1'b1;
          ok = rah.randomize();
          `checkd(ok, 1);
          `checkd(rah.p, rah.s.o.v);
          `checkd(rah.q, rah.h.v);
          orderCycle[rah.h.r] = 1'b1;
        end
        `checkd(cycle, 4'hf);
        `checkd(readCycle, 4'hf);
        `checkd(orderCycle, 4'hf);
      end
    end

    // Through a null handle, randomize() fails, and the solved variables keep their values
    hn.s.o = null;
    hn.p = 8'd9;
    ok = hn.randomize();
    `checkd(ok, 0);
    `checkd(hn.p, 9);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
