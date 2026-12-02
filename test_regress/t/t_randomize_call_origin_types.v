// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects reached by objects holding them through handles of many kinds of types: parameterized
// classes, an interface class, typedefs, structs and arrays of structs, a struct of an object held
// through a handle of its base class; each call is a member call of the call it is in, so the
// callbacks run as many times as before (objects held in structs keep no once-per-call state)

class Leaf;
  rand bit [7:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

// Parameterized classes
class Box #(type T = Leaf);
  rand T item;
  function new;
    item = new;
  endfunction
endclass

class PBase #(int W = 8);
  rand bit [W-1:0] w;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class PDer #(int W = 8) extends PBase #(W);
  rand bit [W-1:0] w2;
endclass

class ParamHolder;
  rand Box #(Leaf) box;
  rand PBase #(4) pb;
  function new;
    PDer #(4) d;
    box = new;
    d = new;
    pb = d;
  endfunction
endclass

// An interface class implemented by a class no rand handle of its own class holds
interface class J;
  pure virtual function int id();
endclass

class NT implements J;
  rand bit [7:0] v;
  int pre;
  int post;
  virtual function int id();
    return 1;
  endfunction
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class NT2 extends NT;
endclass

class IfaceHolder;
  rand J j;
  rand J js[2];
  function new;
    NT2 n2;
    NT n1;
    n1 = new;
    j = n1;
    n2 = new;
    js[0] = n2;
    js[1] = n2;
  endfunction
endclass

// Typedef'd handles
typedef Leaf leaf_t;
typedef leaf_t leaf2_t;

class TypedefHolder;
  rand leaf_t a;
  rand leaf2_t b[2];
  rand leaf2_t q[$];
  function new;
    a = new;
    b[0] = new;
    b[1] = b[0];
    q.push_back(a);
  endfunction
endclass

// Structs holding handles: nested, arrays of structs
typedef struct {
  rand Leaf l;
} s1_t;

typedef struct {
  rand s1_t in;
  rand Leaf arr[2];
} s2_t;

class StructHolder;
  rand s2_t s;
  rand s1_t sa[2];
  function new;
    s.in.l = new;
    s.arr[0] = new;
    s.arr[1] = s.arr[0];
    sa[0].l = new;
    sa[1].l = sa[0].l;
  endfunction
endclass

// A struct member of an object held through a handle of its base class
class SBase;
  rand bit [7:0] b;
endclass

class SDer extends SBase;
  rand s1_t s;
  function new;
    s.l = new;
  endfunction
endclass

class BaseHolder;
  rand SBase h;
  function new;
    SDer d;
    d = new;
    h = d;
  endfunction
endclass

// A struct holding a handle of a class with a struct member holding a handle
typedef struct {
  rand SDer d;
} s3_t;

class DeepHolder;
  rand s3_t s;
  function new;
    s.d = new;
  endfunction
endclass

// Calls of other kinds by callbacks of an object held in a struct
class CbLeaf;
  rand bit [7:0] v;
  bit [7:0] free;
  int pre;
  int post;
  int with_ok;
  function void pre_randomize();
    ++pre;
    if (std::randomize(free) with {free > 8'd3;} != 1) $stop;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

typedef struct {
  rand CbLeaf c;
} s4_t;

class CbHolder;
  rand s4_t s;
  rand Leaf l;
  function new;
    s.c = new;
    l = new;
  endfunction
  function void post_randomize();
    CbLeaf c = s.c;
    c.with_ok = c.randomize() with {v != 8'd0;};
  endfunction
endclass

module t;
  initial begin
    int res;
    ParamHolder ph;
    IfaceHolder ih;
    TypedefHolder th;
    StructHolder sh;
    BaseHolder bh;
    DeepHolder dh;
    CbHolder ch;
    SDer sd;
    NT nt;
    NT nt2;
    ph = new;
    ih = new;
    th = new;
    sh = new;
    bh = new;
    dh = new;
    ch = new;
    repeat (2) begin
      res = ph.randomize();
      `checkd(res, 1);
      res = ih.randomize();
      `checkd(res, 1);
      res = th.randomize();
      `checkd(res, 1);
      res = sh.randomize();
      `checkd(res, 1);
      res = bh.randomize();
      `checkd(res, 1);
      res = dh.randomize();
      `checkd(res, 1);
      res = ch.randomize() with {l.v > 8'd1;};
      `checkd(res, 1);
    end
    $cast(sd, bh.h);
    $cast(nt, ih.j);
    $cast(nt2, ih.js[0]);
    `checkd(ph.box.item.pre, 2);
    `checkd(ph.box.item.post, 2);
    `checkd(ph.pb.pre, 2);
    `checkd(ph.pb.post, 2);
    `checkd(nt.pre, 2);
    `checkd(nt.post, 2);
    `checkd(nt2.pre, 2);
    `checkd(nt2.post, 2);
    `checkd(th.a.pre, 2);
    `checkd(th.a.post, 2);
    `checkd(th.b[0].pre, 2);
    `checkd(th.b[0].post, 2);
    `checkd(sh.s.in.l.pre, 2);
    `checkd(sh.s.in.l.post, 2);
    // Reached by two elements of a struct: once per call, as through any two handles
    `checkd(sh.s.arr[0].pre, 2);
    `checkd(sh.s.arr[0].post, 2);
    `checkd(sh.sa[0].l.pre, 2);
    `checkd(sh.sa[0].l.post, 2);
    `checkd(sd.s.l.pre, 2);
    `checkd(sd.s.l.post, 2);
    `checkd(dh.s.d.s.l.pre, 2);
    `checkd(dh.s.d.s.l.post, 2);
    // Randomized again by the holder's post_randomize()
    `checkd(ch.s.c.pre, 4);
    `checkd(ch.s.c.post, 4);
    `checkd(ch.s.c.with_ok, 1);
    `checkd(ch.l.pre, 2);
    `checkd(ch.l.post, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
