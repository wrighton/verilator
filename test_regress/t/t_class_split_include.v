// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define STRINGIFY(x) `"x`"
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pa;
  typedef class Node;
  typedef struct {
    Node node;
    int weight;
  } edge_t;
  // Holds its own class, and itself through a struct in a queue
  class Node;
    static int count  /*verilator public_flat_rw*/;
    static edge_t first  /*verilator public_flat_rw*/;
    Node next;
    edge_t edges[$];
    int value;
    function new(int v);
      value = v;
      ++count;
    endfunction
  endclass
endpackage

package pb;
  // Holds a class of another package, also as an associative array key
  class Holder;
    static int made;
    int byNode[pa::Node];
    pa::Node last;
    function void add(pa::Node n, int w);
      byNode[n] = w;
      last = n;
      ++made;
    endfunction
  endclass
  class Derived extends Holder;
    function int sum();
      int s = 0;
      foreach (byNode[n]) s += byNode[n] + n.value;
      return s;
    endfunction
  endclass
  class Param #(
      int W = 4
  );
    static int uses;
    static function int width();
      ++uses;
      return W;
    endfunction
  endclass
endpackage

// A class-scoped struct a module uses, in a class holding another class, also through extends
// and a covergroup
class Held;
  int k = 4;
endclass
class HeldDerived extends Held;
endclass
class Scoped;
  typedef struct {
    int a;
    string s;
  } s_t;
  static s_t gs;
  HeldDerived held;
  Held heldq[$];
  int sampled;
  covergroup cg;
    coverpoint sampled;
  endgroup
  function new();
    cg = new;
  endfunction
  function void sample (int v);
    sampled = v;
    cg.sample();
  endfunction
endclass

// Struct types of classes holding other classes, used only in another class's functions, as an
// argument, a local and a return value
class HeldByArg;
  int v = 3;
endclass
class HeldByLocal;
  int q = 2;
endclass
class ArgOwner;
  typedef struct {int a;} s_t;
  HeldByArg held;
endclass
class LocalOwner;
  typedef struct {int k;} k_t;
  HeldByLocal held;
endclass
class Uses;
  function int f(ArgOwner::s_t x);
    return x.a + 1;
  endfunction
  function int g();
    LocalOwner::k_t loc;
    loc.k = 4;
    return loc.k;
  endfunction
  function ArgOwner::s_t mk();
    ArgOwner::s_t r;
    r.a = 9;
    return r;
  endfunction
endclass

// A member of another package's class referenced only in a returned expression
package pr;
  class Threshold;
    static int thr = 0;
  endclass
endpackage
class Counter;
  int vals[$] = '{1, 2, 3};
  function int count_above();
    return vals.sum() with (int'(item > pr::Threshold::thr));
  endfunction
endclass

// A static function of another package's class called, with no member referenced
package pc;
  class Doubler;
    static function int twice(int x);
      return 2 * x;
    endfunction
  endclass
endpackage
class Caller;
  function int call(int x);
    return pc::Doubler::twice(x) + 1;
  endfunction
endclass

// Public static members of several kinds, read through the table of public variables
class Pub;
  typedef struct packed {
    logic [7:0] a;
    logic [7:0] b;
  } ps_t;
  static int g = 'h3f;
  static int forced /*verilator forceable*/ = 'h2a;
  static ps_t ps = '{a: 8'h12, b: 8'h34};
  static logic [95:0] w = 96'h1_00000000_0000_0055;
  static ps_t pa[2] = '{'{a: 8'h56, b: 8'h78}, '{a: 8'h9a, b: 8'hbc}};
endclass

// A struct holding a class handle, printed
package pp;
  class Printed;
    int v = 1;
  endclass
  typedef struct {
    int a;
    Printed h;
  } s_t;
endpackage

`ifdef PUBLIC_READ
import "DPI-C" context function int scope_read(
  string part,
  string name
);
`endif

module t;
  initial begin
    pp::s_t s;
    s.a = 2;
    s.h = new;
`ifdef VERILATOR
`ifndef PROTECT_IDS
    `checkd($sformatf("%p", s) == "'{a:'h2, h:pp::Printed}", 1'b1);
`endif
`endif
    `checkd(s.h.v, 1);
  end

  initial begin
    Uses uses;
    ArgOwner::s_t arg;
    uses = new;
    arg.a = 5;
    `checkd(uses.f(arg), 6);
    `checkd(uses.g(), 4);
    `checkd(uses.mk().a, 9);
  end

  initial begin
    Scoped scoped;
    Scoped::gs.a = 6;
    `checkd(Scoped::gs.a, 6);
    scoped = new;
    scoped.sample(3);
    `checkd(scoped.sampled, 3);
  end

  initial begin
    Counter counter;
    counter = new;
    pr::Threshold::thr = 1;
    `checkd(counter.count_above(), 2);
  end

  initial begin
    Caller caller;
    caller = new;
    `checkd(caller.call(4), 9);
  end

  initial begin
    `checkd(Pub::g, 'h3f);
`ifdef PUBLIC_READ
    `checkd(scope_read("Pub__Vclpkg", "g"), 'h3f);
    `checkd(scope_read("Pub__Vclpkg", "forced"), 'h2a);
    `checkd(scope_read("Pub__Vclpkg", "ps"), 'h1234);
    `checkd(scope_read("Pub__Vclpkg", "w"), 'h55);
    `checkd(scope_read("Pub__Vclpkg", "pa"), 'h5678);
`endif
  end

  initial begin
    pa::Node a;
    pa::Node b;
    pb::Derived d;
    pa::edge_t e;
    a = new(1);
    b = new(2);
    d = new;
    a.next = b;
    e.node = a;
    e.weight = 5;
    b.edges.push_back(e);
    d.add(a, 10);
    d.add(b, 20);
    pa::Node::first = e;
    `checkd(pa::Node::count, 2);
    `checkd(pa::Node::first.node.next.value, 2);
    `checkd(pb::Holder::made, 2);
    `checkd(d.sum(), 33);
    `checkd(d.last.value, 2);
    `checkd(b.edges[0].node.next.value, 2);
    `checkd(pb::Param#(7)::width(), 7);
    `checkd(pb::Param#(7)::uses, 1);
    // Break the cycle of handles, so the objects are freed
    b.edges.delete();
    pa::Node::first.node = null;
  end

`ifdef TRACE
  initial begin
    $dumpfile(`STRINGIFY(`TEST_DUMPFILE));
    $dumpvars;
  end
`endif

  initial begin
    // After the checks above, all at time 0
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
