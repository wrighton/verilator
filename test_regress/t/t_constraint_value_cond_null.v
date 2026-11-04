// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  bit flag;
  rand bit [6:0] v;
  bit [1:0] k;
  Item nxt;
  virtual function int f();
    return 1;
  endfunction
  function Item next();
    return nxt;
  endfunction
endclass

class ValueConditional;
  Item item;
  rand bit pick;
  // This is a value conditional, not an if/implication guard. Turning its invalid
  // condition into #b0 would make the enclosing logical negation spuriously true.
  constraint c {!((item.flag == 1) ? pick : 1'b0);}
endclass

// A '?:' of a value evaluates its condition, also with a random arm, before either arm
class Selector;
  Item a;
  Item b;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c {x == ((a.v > 3 && b.v > 3) ? y : 7'd2);}
endclass

// As is a selector whose evaluation reads through a null handle itself
class SelectorWith;
  Item items[3];
  int a[3] = '{1, 2, 3};
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c {x == ((a.sum() with (int'(items[item.index].v) * item) > 0) ? y : 7'd2);}
endclass

// Neither is a selector of a constraint turned off, nor one reading an element out of range,
// which reads the default
class SelectorOff;
  Item a;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c_null {x == ((a.v > 3) ? y : 7'd2);}
  constraint c_range {x == ((st[k] == 0) ? y : 7'd3);}
endclass

// A warning names the read that finds its handle null, a read of a chain of class handle
// members; nothing through an index is named
class Reads;
  Item a;
  Item b;
  Item c;
  Item arr[4];
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [7:0] n;
  constraint c_y {y > 7'd90;}
  constraint c_sum {n == a.v + b.v;}
  constraint c_and {x == ((a.v > 3 && b.v > 3) ? y : 7'd2);}
  constraint c_or {x == (((a.v > 3 && b.v > 3) || c.v > 3) ? y : 7'd3);}
  constraint c_index {x == ((arr[b.k].v > 3) ? y : 7'd4);}
  constraint c_elem {x == ((arr[b.k].v > 3) ? y : 7'd5);}
  Item m[string];
  constraint c_key {x == ((m["k"].v > 3) ? y : 7'd6);}
endclass

class Box;
  Item h;
endclass

// Of reads of two null handles, the first evaluated
class Order;
  Item first;
  Item second;
  rand bit [7:0] n;
  constraint c {n == first.v + second.v;}
endclass

class Arr;
  bit [3:0] arr[2];
endclass

// An array a foreach in a branch iterates through a null handle is named by its path, also
// through an index
class Branches;
  Arr hs[2];
  Arr m[string];
  int k = 1;
  rand bit [6:0] x;
  constraint c_index {
    if (k > 0) {
      foreach (hs[1].arr[i]) x != 7'(hs[1].arr[i]);
    }
  }
  constraint c_key {
    if (k > 0) {
      foreach (m["zz"].arr[i]) x != 7'(m["zz"].arr[i]);
    }
  }
endclass

// Of a path, the read whose handle is null
class Path;
  Box o;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_value_o {x == o.h.v;}
  constraint c_select_o {x == ((o.h.v > 3) ? y : 7'd2);}
  constraint c_value_h {x == o.h.v;}
  constraint c_select_h {x == ((o.h.v > 3) ? y : 7'd3);}
endclass

// Nothing read with a call through a handle is named, of a value or of a condition
class Calls;
  Item a;
  Item b;
  Item c;
  Item arr[4];
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_index {x == ((arr[c.f()].v > 3) ? y : 7'd2);}
  constraint c_call {x == (((a.f() + int'(b.v)) > 3) ? y : 7'd3);}
  constraint c_read {x == (((a.f() + int'(b.v)) > 3) ? y : 7'd4);}
  constraint c_result {x == ((a.next().v > 3) ? y : 7'd5);}
  constraint c_value_index {x == arr[c.f()].v;}
  constraint c_value_call {x == 7'(a.f() + b.v);}
  constraint c_value_read {x == 7'(a.f() + b.v);}
  constraint c_value_result {x == a.next().v;}
endclass

// An index on the path of a read of the condition is evaluated once
class Counted;
  Item arr[4];
  int calls;
  rand bit [6:0] x;
  rand bit [6:0] y;
  function int cnt();
    ++calls;
    return 1;
  endfunction
  constraint c_y {y > 7'd90;}
  constraint c {x == ((arr[cnt()].v > 3) ? y : 7'd2);}
endclass

// Names are given as text, also of escaped identifiers, and are protected as others are
class Escaped;
  Item \h%d ;
  Item \h.x ;
  Item TOP;
  Item \q%d [3:1];
  int qi = 2;
  Arr \o%d ;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_value {x == \h%d .v;}
  constraint c_select {x == ((\h%d .v > 3) ? y : 7'd2);}
  constraint c_dot_value {x == \h.x .v;}
  constraint c_dot_select {x == ((\h.x .v > 3) ? y : 7'd3);}
  constraint c_top_value {x == TOP.v;}
  constraint c_top_select {x == ((TOP.v > 3) ? y : 7'd4);}
  constraint c_index_value {x == \q%d [qi].v;}
  constraint c_index_select {x == ((\q%d [qi].v > 3) ? y : 7'd5);}
  constraint c_each {foreach (\o%d .arr[k]) x != 7'(\o%d .arr[k]);}
endclass

class Items;
  Item items[3];
endclass

// Nor is a read through an element a reduction's item selects, unlike a read of a chain
class InWith;
  Items o;
  Box b;
  int a[3] = '{1, 2, 3};
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [7:0] n;
  constraint c_y {y > 7'd90;}
  constraint c_value_o {n == 8'(a.sum() with (int'(o.items[item.index].v) * item));}
  constraint c_select_o {x == ((a.sum() with (int'(o.items[item.index].v) * item) > 0) ? y : 7'd2);}
  constraint c_value_e {n == 8'(a.sum() with (int'(o.items[item.index].v) * item));}
  constraint c_select_e {x == ((a.sum() with (int'(o.items[item.index].v) * item) > 0) ? y : 7'd3);}
  constraint c_value_b {n == 8'(a.sum() with (int'(b.h.v) * item));}
  constraint c_select_b {x == ((a.sum() with (int'(b.h.v) * item) > 0) ? y : 7'd4);}
  constraint c_value_h {n == 8'(a.sum() with (int'(b.h.v) * item));}
  constraint c_select_h {x == ((a.sum() with (int'(b.h.v) * item) > 0) ? y : 7'd5);}
endclass

typedef struct {Item h;} holder_t;
class Holder;
  holder_t s;
endclass

// Reads of chains through structs are named by their paths, unlike reads through an index
class InStruct;
  Holder o;
  holder_t s[2];
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_value_o {x == o.s.h.v;}
  constraint c_select_o {x == ((o.s.h.v > 3) ? y : 7'd2);}
  constraint c_value_h {x == o.s.h.v;}
  constraint c_select_h {x == ((o.s.h.v > 3) ? y : 7'd3);}
  constraint c_elem {x == ((s[1].h.v > 3) ? y : 7'd4);}
endclass

typedef struct {Item ite;} reserved_t;

// Names of struct members are protected as others are, also of solver reserved words and of
// names VIdProtect passes through
class Words;
  reserved_t bvand;
  holder_t vlSelf;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_res_value {x == bvand.ite.v;}
  constraint c_res_select {x == ((bvand.ite.v > 3) ? y : 7'd2);}
  constraint c_pass_value {x == vlSelf.h.v;}
  constraint c_pass_select {x == ((vlSelf.h.v > 3) ? y : 7'd3);}
endclass

module t;
  initial begin
    automatic int res;
    begin
      automatic ValueConditional v = new;
      res = v.randomize();
      $display("randomize=%0d", res);
    end
    // Test: a selector reading a null handle fails randomize(), not the simulation
    begin
      automatic Selector s = new;
      s.b = new;
      s.b.v = 7'd2;
      res = s.randomize();
      `checkd(res, 0);
      s.a = new;
      s.a.v = 7'd5;
      s.b.v = 7'd5;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
      s.a.v = 7'd2;
      s.b = null;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, 7'd2);
    end
    begin
      automatic SelectorWith s = new;
      s.items[0] = new;
      s.items[2] = new;
      res = s.randomize();
      `checkd(res, 0);
      s.items[1] = new;
      s.items[1].v = 7'd1;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
    end
    // Test: the warnings name 'b.v', 'b.v' and 'c.v', and unsatisfied constraints are warned of
    // the reads through an index
    begin
      automatic Reads r = new;
      r.constraint_mode(0);
      r.c_sum.constraint_mode(1);
      r.a = new;
      r.a.v = 7'd5;
      res = r.randomize();
      `checkd(res, 0);
      r.c_sum.constraint_mode(0);
      r.c_and.constraint_mode(1);
      res = r.randomize();
      `checkd(res, 0);
      r.c_and.constraint_mode(0);
      r.c_or.constraint_mode(1);
      r.a.v = 7'd2;
      res = r.randomize();
      `checkd(res, 0);
      r.c_or.constraint_mode(0);
      r.c_index.constraint_mode(1);
      res = r.randomize();
      `checkd(res, 0);
      r.c_index.constraint_mode(0);
      r.c_elem.constraint_mode(1);
      r.b = new;
      r.b.k = 2'd2;
      res = r.randomize();
      `checkd(res, 0);
      r.arr[2] = new;
      r.arr[2].v = 7'd9;
      r.c_y.constraint_mode(1);
      res = r.randomize();
      `checkd(res, 1);
      `checkd(r.x, r.y);
      r.c_y.constraint_mode(0);
      r.c_elem.constraint_mode(0);
      r.c_key.constraint_mode(1);
      r.m["k"] = null;
      res = r.randomize();
      `checkd(res, 0);
    end
    // Test: the warnings name 'o.h', 'o.h', 'o.h.v' and 'o.h.v'
    begin
      automatic Path p = new;
      p.constraint_mode(0);
      p.c_value_o.constraint_mode(1);
      res = p.randomize();
      `checkd(res, 0);
      p.c_value_o.constraint_mode(0);
      p.c_select_o.constraint_mode(1);
      res = p.randomize();
      `checkd(res, 0);
      p.o = new;
      p.c_select_o.constraint_mode(0);
      p.c_value_h.constraint_mode(1);
      res = p.randomize();
      `checkd(res, 0);
      p.c_value_h.constraint_mode(0);
      p.c_select_h.constraint_mode(1);
      res = p.randomize();
      `checkd(res, 0);
    end
    // Test: the warning names 'first.v'
    begin
      automatic Order o = new;
      res = o.randomize();
      `checkd(res, 0);
    end
    // Test: the warnings name 'hs[1].arr' and 'm[].arr'
    begin
      automatic Branches b = new;
      b.c_key.constraint_mode(0);
      res = b.randomize();
      `checkd(res, 0);
      b.c_index.constraint_mode(0);
      b.c_key.constraint_mode(1);
      b.m["zz"] = null;
      res = b.randomize();
      `checkd(res, 0);
      b.hs[1] = new;
      b.m["zz"] = new;
      b.c_index.constraint_mode(1);
      res = b.randomize();
      `checkd(res, 1);
    end
    // Test: unsatisfied constraints of the conditions and unnamed reads of the values, of calls
    // through null handles, of a read beside one and of a read through a null handle one returns
    begin
      automatic Calls c = new;
      foreach (c.arr[i]) c.arr[i] = new;
      c.constraint_mode(0);
      c.c_index.constraint_mode(1);
      res = c.randomize();
      `checkd(res, 0);
      c.c_index.constraint_mode(0);
      c.c_call.constraint_mode(1);
      c.b = new;
      res = c.randomize();
      `checkd(res, 0);
      c.c_call.constraint_mode(0);
      c.c_read.constraint_mode(1);
      c.a = new;
      c.b = null;
      res = c.randomize();
      `checkd(res, 0);
      c.c_read.constraint_mode(0);
      c.c_result.constraint_mode(1);
      res = c.randomize();
      `checkd(res, 0);
      c.c_result.constraint_mode(0);
      c.a = null;
      c.b = new;
      c.c_value_index.constraint_mode(1);
      res = c.randomize();
      `checkd(res, 0);
      c.c_value_index.constraint_mode(0);
      c.c_value_call.constraint_mode(1);
      res = c.randomize();
      `checkd(res, 0);
      c.c_value_call.constraint_mode(0);
      c.c_value_read.constraint_mode(1);
      c.a = new;
      c.b = null;
      res = c.randomize();
      `checkd(res, 0);
      c.c_value_read.constraint_mode(0);
      c.c_value_result.constraint_mode(1);
      res = c.randomize();
      `checkd(res, 0);
    end
    // Test: one call of the index function per randomize()
    begin
      automatic Counted c = new;
      foreach (c.arr[i]) c.arr[i] = new;
      c.arr[1].v = 7'd5;
      res = c.randomize();
      `checkd(res, 1);
      `checkd(c.x, c.y);
      `checkd(c.calls, 1);
      res = c.randomize();
      `checkd(res, 1);
      `checkd(c.calls, 2);
    end
    // Test: the warnings name 'h%d.v', 'h%d.v', 'h.x.v', 'h.x.v', 'TOP.v' and 'TOP.v', then an
    // unnamed read and an unsatisfied constraint, through an index, and 'o%d.arr'
    begin
      automatic Escaped e = new;
      e.constraint_mode(0);
      e.c_value.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_value.constraint_mode(0);
      e.c_select.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_select.constraint_mode(0);
      e.c_dot_value.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_dot_value.constraint_mode(0);
      e.c_dot_select.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_dot_select.constraint_mode(0);
      e.c_top_value.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_top_value.constraint_mode(0);
      e.c_top_select.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_top_select.constraint_mode(0);
      e.c_index_value.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_index_value.constraint_mode(0);
      e.c_index_select.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
      e.c_index_select.constraint_mode(0);
      e.c_each.constraint_mode(1);
      res = e.randomize();
      `checkd(res, 0);
    end
    // Test: unnamed reads of the values and unsatisfied constraints of the conditions, then the
    // warnings name 'b.h', 'b.h', 'b.h.v' and 'b.h.v'
    begin
      automatic InWith w = new;
      w.constraint_mode(0);
      w.c_value_o.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_value_o.constraint_mode(0);
      w.c_select_o.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.o = new;
      w.o.items[0] = new;
      w.o.items[2] = new;
      w.c_select_o.constraint_mode(0);
      w.c_value_e.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_value_e.constraint_mode(0);
      w.c_select_e.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.o.items[1] = new;
      w.o.items[0].v = 7'd2;
      w.o.items[1].v = 7'd3;
      w.o.items[2].v = 7'd4;
      w.c_value_e.constraint_mode(1);
      w.c_y.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 1);
      `checkd(w.n, 8'd20);
      `checkd(w.x, w.y);
      w.constraint_mode(0);
      w.c_value_b.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_value_b.constraint_mode(0);
      w.c_select_b.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.b = new;
      w.c_select_b.constraint_mode(0);
      w.c_value_h.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_value_h.constraint_mode(0);
      w.c_select_h.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.b.h = new;
      w.b.h.v = 7'd1;
      w.c_value_h.constraint_mode(1);
      w.c_y.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 1);
      `checkd(w.n, 8'd6);
      `checkd(w.x, w.y);
    end
    // Test: the warnings name 'o.s', 'o.s', 'o.s.h.v' and 'o.s.h.v', then an unsatisfied
    // constraint through an index
    begin
      automatic InStruct is = new;
      is.constraint_mode(0);
      is.c_value_o.constraint_mode(1);
      res = is.randomize();
      `checkd(res, 0);
      is.c_value_o.constraint_mode(0);
      is.c_select_o.constraint_mode(1);
      res = is.randomize();
      `checkd(res, 0);
      is.o = new;
      is.c_select_o.constraint_mode(0);
      is.c_value_h.constraint_mode(1);
      res = is.randomize();
      `checkd(res, 0);
      is.c_value_h.constraint_mode(0);
      is.c_select_h.constraint_mode(1);
      res = is.randomize();
      `checkd(res, 0);
      is.c_select_h.constraint_mode(0);
      is.c_elem.constraint_mode(1);
      is.s[0].h = new;
      res = is.randomize();
      `checkd(res, 0);
    end
    // Test: the warnings name 'bvand.ite.v', 'bvand.ite.v', 'vlSelf.h.v' and 'vlSelf.h.v'
    begin
      automatic Words w = new;
      w.constraint_mode(0);
      w.c_res_value.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_res_value.constraint_mode(0);
      w.c_res_select.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_res_select.constraint_mode(0);
      w.c_pass_value.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
      w.c_pass_value.constraint_mode(0);
      w.c_pass_select.constraint_mode(1);
      res = w.randomize();
      `checkd(res, 0);
    end
    // Test: an error neither of a selector turned off nor of one out of range
    begin
      automatic SelectorOff s = new;
      s.c_null.constraint_mode(0);
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
