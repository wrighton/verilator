// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

typedef class Cls;

class Cls;
  integer imembera;
  integer imemberb;
endclass : Cls

function automatic int takes_int(int i);
  return i;
endfunction

module t;

  initial begin
    string a [*];
    string k;
    string v;

    Cls x;
    int w [*];
    Cls cw [*];
    int q[$];
    int r;
    int n2 [*] [2];
    int n3 [*] [3];
    bit b;

    v = a.num("badarg");
    v = a.size("badarg");
    v = a.exists();  // Bad
    v = a.exists(k, "bad2");
    a.delete(k, "bad2");

    a.sort;  // Not legal on assoc
    a.rsort;  // Not legal on assoc
    a.reverse;  // Not legal on assoc
    a.shuffle;  // Not legal on assoc

    a.first;  // Not legal on wildcard
    a.last;  // Not legal on wildcard
    a.next;  // Not legal on wildcard
    a.prev;  // Not legal on wildcard
    a.unique_index;  // Not legal on wildcard
    a.find_index;  // Not legal on wildcard
    a.find_first_index;  // Not legal on wildcard
    a.find_last_index;  // Not legal on wildcard

    a[x] = "bad";

    a.bad_not_defined();

    r = takes_int(w);  // Array to scalar argument
    q = {q, cw};  // Concatenation item is neither an element nor array of elements
    n2 = n3;  // Unmatched array sizes
  end

  // Index-returning methods are illegal even when used as expressions
  // (IEEE 1800-2023 7.8.1, 7.9.4-7.9.7). Report each error without an internal error.
  class C;
    int mm[*];
    function void walk();
      int id;
      if (mm.first(id)) begin
        do begin
          mm[id] = 0;
        end while (mm.next(id));
      end
    endfunction
  endclass

  initial begin
    C c;
    c = new;
    c.walk();
  end

  typedef int wildcard_t[*];
  initial begin
    wildcard_t mm;
    int id;
    if (mm.last(id)) begin
      do begin
        mm[id] = 0;
      end while (mm.prev(id));
    end
  end

  // A real pattern key, like a real index, is not integral (IEEE 1800-2023 7.8.1)
  initial begin
    int rw[*];
    rw = '{2.0: 1};
  end

  // Methods returning arrays of values are non-standard, and indices of elements are not legal
  // (IEEE 1800-2023 7.8.1)
  class P #(
      type T = int
  );
    static function void f();
      T a[*];
      T q[$];
      q = a.find();
      q = a.find_first() with (item.index == "a");
    endfunction
  endclass
  initial begin
    int w[*];
    int q[$];
    int r;
    chandle c;
    w = '{"a": 1, "b": 2};
    q = w.min();
    q = w.max() with (item.index == "a" ? 9 : item);
    q = w.unique() with (item % 2);
    q = w.find() with (item > 1);
    q = w.find_first() with (item > 1);
    q = w.find_last() with (item > 1);
    q = w.map() with (item + 1);
    r = w.sum() with (item.index == "a" ? item : 0);
    r = w.sum(x) with (q.sum(y) with (x.index == "a" ? y : 0));
    r = w.sum() with (item.index);
    q = w.find();
    q = w.find_first;
    q = w.map;
    q = w.min(1);
    q = w.unique with (c);
    r = w.sum() with (item.index.len());
    r = w.sum() with ({item.index, item});
    q = w.find() with (item.index == "a" && item > 0);
    r = w.sum() with (item.index.substr(0, 0) == "a");
    r = w.sum() with (item.index.toupper() == "A");
    r = w.sum() with (item.index.atoi());
    r = w.sum() with ({item.index, "x"});
    P#(int)::f();
    P#(byte)::f();
    // Legal
    r = w.sum() with (q.sum() with (item.index));
  end
endmodule
