// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

class Foo;
  rand int x;
endclass

class Cls;
  rand int assocarr[string];
  rand int dynarr[][];
  rand int q[$];
  rand Cls cls;
  rand int i;
  rand Foo foo;
  rand int y;
  int st;
  constraint dynsize {
    dynarr.size < 20;
    dynarr.size > 0;
    dynarr[1].size < 10;
  }
  constraint statedep { i < st + 2; }
  constraint global_constraint {
    foo.x < y;
  }
  constraint qback {
    q[$] == 1;
    q[$ - 1] == 2;
  }
endclass

class Elem;
  rand bit [3:0] y;
endclass

class Calls;
  rand Elem q[$];
  // A field of a call result in a constraint is only ignored
  constraint c_ignored { soft q.unique()[0].y == 4'h5; }
endclass

// Sizes of elements of arrays of arrays the solve does not give
class ElemSizes;
  rand bit [6:0] d3[][][];
  rand bit [6:0] fx[1:3][];
  constraint c_deep {foreach (d3[i, j]) d3[i][j].size() < 4;}
  constraint c_of_arrays {foreach (d3[i]) d3[i].size() < 4;}
  constraint c_fixed {foreach (fx[i]) fx[i].size() < 4;}
  constraint c_fixed_const {fx[2].size() < 4;}
  static rand bit [6:0] st[][];
  constraint c_static {foreach (st[i]) st[i].size() < 4;}
  rand bit [6:0] m[][];
  rand bit [6:0] sb[][];
  // In a foreach over an element, whose size the solve gives
  constraint c_over_elem {
    foreach (m[i]) m[i].size() == 3;
    foreach (m[i]) foreach (m[i][j]) sb[j].size() == 3;
  }
  // In the 'with' of a method other than a reduction
  constraint c_locator {(m.find_first() with (item.size() == 2)).size() == 1;}
endclass

// Sizes of elements of an array selected by the index of a foreach over another array, other
// than one side of a comparison, alone a hard constraint in a foreach over a dynamic array or
// queue of integral or structure elements, of arrays of the class alone
class SiblingSub;
  rand bit [6:0] hb[][];
endclass
class SiblingCond;
  int a[] = '{1, 1};
  int c[] = '{0};
  int r[2] = '{1, 1};
  int aa[int] = '{0: 1};
  SiblingSub hs[$];
  bit [1:0] p;
  string str = "ab";
  bit [2:0] w[][];
  rand bit [6:0] b[][];
  rand bit [6:0] b2[][];
  rand SiblingSub h;
  constraint c_soft {foreach (a[i]) soft b[i].size() == 3;}
  constraint c_if {foreach (a[i]) if (a[i] == 1) b[i].size() == 3;}
  constraint c_impl {foreach (a[i]) (a[i] == 1) -> b[i].size() == 3;}
  constraint c_outer {if (a.size() > 0) foreach (a[i]) b[i].size() == 3;}
  constraint c_nested {foreach (a[i]) foreach (c[j]) b[i].size() == 3;}
  constraint c_dist {foreach (a[i]) b[i].size() dist {1 := 1, 2 := 1};}
  constraint c_held {foreach (a[i]) h.hb[i].size() == 3;}
  constraint c_inside {foreach (a[i]) b[i].size() inside {1, 2};}
  constraint c_not {foreach (a[i]) !(b[i].size() != 3);}
  constraint c_expr {foreach (a[i]) b[i].size() + 1 == 4;}
  constraint c_or {foreach (a[i]) b[i].size() == 3 || a[i] == 0;}
  constraint c_fixed {foreach (r[i]) b[i].size() == 3;}
  constraint c_assoc {foreach (aa[i]) b[i].size() == 3;}
  constraint c_handles {foreach (hs[i]) b[i].size() == 3;}
  constraint c_packed {foreach (p[i]) b[i].size() == 3;}
  constraint c_string {foreach (str[i]) b[i].size() == 3;}
  constraint c_two_dim {foreach (w[i, j]) b[i].size() > w[i][j];}
  constraint c_two_sizes {
    foreach (a[i]) b[i].size() == b2[i].size();
    foreach (b[i]) b[i].size() == b2[i].size();
  }
  constraint c_held_over {foreach (h.hb[i]) b[i].size() == 3;}
endclass

// IEEE 1800-2023 18.5.12 example
class SList;
  rand int n;
  rand SList next;
  constraint sort { if (next != null) n < next.n; }
endclass

module t;
  Cls obj;
  SList head;
  Calls calls;
  ElemSizes elemSizes;
  SiblingCond siblingCond;
  int res;

  initial begin
    obj = new;
    obj.foo = new;
    res = obj.randomize();
    res = obj.randomize() with { dynarr.size > 2; };
    head = new;
    head.next = new;
    res = head.randomize();
    calls = new;
    res = calls.randomize();
    elemSizes = new;
    res = elemSizes.randomize();
    siblingCond = new;
    res = siblingCond.randomize();
  end
endmodule
