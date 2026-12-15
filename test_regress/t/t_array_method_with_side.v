// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Counter;
  static int n;
  static function int count(int x);
    n++;
    return x;
  endfunction
endclass

// Side effects of a function called in an array method 'with' clause
module t;
  int cnt;
  int x;
  int q[$] = '{1, 2, 3};
  int fa[3] = '{1, 2, 3};
  int dd[] = '{1, 2, 3};
  int aa[string] = '{"a": 1, "b": 2, "c": 3};
  int order[$];

  function automatic int count(int x);
    cnt++;
    return x;
  endfunction
  function automatic int bump(ref int b, input int x);
    b++;
    return x;
  endfunction
  function automatic int add(inout int b, input int x);
    b += x;
    return x;
  endfunction
  function automatic int setx(int v);
    x = v;
    return v;
  endfunction
  function automatic int add2(int a, int b);
    return a + b;
  endfunction
  function automatic int sum_counted();
    return q.sum with (count(item));
  endfunction
  // Records the order in which a method evaluates its clause for the elements, each once
  function automatic int visit(int v);
    order.push_back(v);
    return v;
  endfunction
  // The sum of '(item == w) ? setx(9) : x' for the elements in the given order, x being 1 before
  function automatic int replay(int seq[$], int w);
    int xv;
    int sum;
    xv = 1;
    sum = 0;
    foreach (seq[i]) begin
      if (seq[i] == w) xv = 9;
      sum += xv;
    end
    return sum;
  endfunction

  initial begin
    int r;
    int zero;
    int n;
    int found[$];

    cnt = 0;
    r = (q.sum with (count(item))) * 0;
    `checkd(cnt, 3);

    cnt = 0;
    zero = 0;
    r = (q.sum with (count(item))) * zero;
    `checkd(cnt, 3);

    cnt = 0;
    r = q.sum with (count(item));
    r = 5;
    `checkd(cnt, 3);

    Counter::n = 0;
    r = (q.sum with (Counter::count(item))) * zero;
    r = q.sum with (Counter::count(item));
    r = 5;
    `checkd(Counter::n, 6);

    cnt = 0;
    r = (q.sum with (count(item))) ^ (q.sum with (count(item)));
    `checkd(r, 0);
    `checkd(cnt, 6);

    cnt = 0;
    void'(q.sum with (count(item)));
    `checkd(cnt, 3);

    cnt = 0;
    if ((q.sum with (count(item))) != 0) begin
    end
    `checkd(cnt, 3);

    cnt = 0;
    found = q.find with (count(item) > 1);
    `checkd(found.size(), 2);
    `checkd(cnt, 3);

    // Increments in the clause, run once per element
    n = 0;
    r = q.sum with (n++ + item);
    `checkd(n, 3);
    `checkd(r, 9);
    n = 0;
    r = q.sum with (++n + item);
    `checkd(n, 3);
    `checkd(r, 12);
    n = 10;
    r = q.sum with (n-- + item);
    `checkd(n, 7);
    `checkd(r, 33);
    n = 10;
    r = q.sum with (--n + item);
    `checkd(n, 7);
    `checkd(r, 30);

    // Writes by reference and inout arguments of a function
    n = 0;
    r = q.sum with (bump(n, item));
    `checkd(n, 3);
    `checkd(r, 6);
    n = 1;
    r = q.sum with (add(n, item));
    `checkd(n, 7);
    `checkd(r, 6);

    // A dead result of a clause with an increment
    n = 0;
    r = q.sum with (n++ + item);
    r = 5;
    `checkd(n, 3);

    // A side effect in a nested clause, or in an argument after the first
    cnt = 0;
    r = (q.sum with (q.sum(j) with (count(j)))) * 0;
    `checkd(cnt, 9);
    cnt = 0;
    r = (q.sum with (add2(item, count(item)))) * 0;
    `checkd(cnt, 3);

    // A write in one branch of the clause, read for the elements after it, in the order the method
    // evaluates the clause in, which IEEE 1800-2023 7.12.3 leaves open
    x = 1;
    order = {};
    r = q.sum with ((visit(item) == 3) ? setx(9) : x);
    `checkd(order.size(), 3);
    `checkd(order.unique().size(), 3);
    `checkd(r, replay(order, 3));
    `checkd(x, 9);
    x = 1;
    order = {};
    r = q.sum with ((visit(item) == 2) ? setx(9) : x);
    `checkd(order.size(), 3);
    `checkd(order.unique().size(), 3);
    `checkd(r, replay(order, 2));
    `checkd(x, 9);

    // Of a fixed-size, a dynamic and an associative array
    cnt = 0;
    r = (fa.sum with (count(item))) * 0;
    `checkd(cnt, 3);
    n = 0;
    r = dd.sum with (n++ + item);
    `checkd(n, 3);
    `checkd(r, 9);
    cnt = 0;
    r = (aa.sum with (count(item))) * 0;
    `checkd(cnt, 3);

    // The clause in a function, called in a loop
    cnt = 0;
    for (int i = 0; i < 2; ++i) r = sum_counted();
    `checkd(cnt, 6);

    // As a later argument of a list, e.g. of $sformatf
    cnt = 0;
    r = (q.sum() with (int'($sformatf("%0d%0d", item, count(1)) != ""))) * zero;
    `checkd(cnt, 3);
    cnt = 0;
    r = (q.sum() with (int'($sformatf("%0d%0d%0d", item, item, count(1)) != ""))) * zero;
    `checkd(cnt, 3);
    cnt = 0;
    r = (q.sum with (int'($sformatf("%0d/%0d", item, cnt++) != ""))) * zero;
    `checkd(cnt, 3);
    cnt = 0;
    r = (q.sum(a) with ((q.sum(b) with (int'($sformatf("%0d/%0d", a + b, cnt++) != ""))) + a)) *
        zero;
    `checkd(cnt, 9);

    // In a nested clause, whose argument of the same name hides the outer one's only inside it
    cnt = 0;
    r = (q.sum with ((q.sum with (count(item))) + item)) * zero;
    `checkd(cnt, 9);
    `checkd(q.sum with ((q.sum with (count(item))) + item), 24);

    // The index of a nested clause hides the outer one's only inside it
    begin
      int a[1:2];
      int b[5:7];
      `checkd(a.sum() with ((b.sum() with (item.index)) + item.index), 39);
    end

    // After a clause, outside any clause, an enum's next() takes a variable step
    begin
      typedef enum {
        EA,
        EB,
        EC
      } e_t;
      e_t e;
      int step;
      step = 2;
      e = EA;
      e = e.next(step);
      `checkd(e, EC);
    end

    // As an array index, bounds checked as the array size is not a power of 2
    begin
      int arr[5];
      arr[1] = 11;
      cnt = 0;
      `checkd(arr[(q.sum with (count(item)))-5], 11);
      `checkd(cnt, 3);
      cnt = 0;
      `checkd(arr[q.sum with (count(item))], 0);  // Index 6 is out of range
      `checkd(cnt, 3);
      cnt = 0;
      arr[(q.sum with (count(item)))-4] = 7;
      `checkd(arr[2], 7);
      `checkd(cnt, 3);
      cnt = 0;
      arr[q.sum with (count(item))] = 8;  // Index 6 is out of range, so nothing is written
      `checkd(cnt, 3);
      `checkd(arr.sum(), 18);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
