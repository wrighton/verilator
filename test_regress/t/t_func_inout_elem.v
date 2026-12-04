// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inout arguments bound to elements of queues and associative arrays, whose select inserts
// the element when written: copied in by a read, and out by a write (IEEE 1800-2023 13.5)

class Holder;
  int q[$];
  string s[$];
endclass

typedef struct {
  int f;
  int g;
} pair_t;

module t;
  int q[$];
  int a[int];
  int w[*];
  int d[];

  function automatic void inc(inout int v);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    v = v + 1;
  endfunction

  task automatic add(inout int v, input int n);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    v = v + n;
  endtask

  function automatic void app(inout string s);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    s = {s, "b"};
  endfunction

  task automatic put(output string s);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    s = "z";
  endtask

  initial begin
    static Holder h = new;
    q = '{10, 20};
    d = new[1];
    inc(q[1]);
    `checkh(q[1], 21);
    inc(a[3]);
    `checkh(a[3], 1);
    `checkh(a.num(), 1);
    inc(w[7]);
    `checkh(w[7], 1);
    inc(d[0]);
    `checkh(d[0], 1);
    add(q[0], 5);
    `checkh(q[0], 15);
    add(a[3], 2);
    `checkh(a[3], 3);
    // The element after the last one is appended once, by the copy-out (IEEE 1800-2023 7.10.1)
    inc(q[q.size()]);
    `checkh(q.size(), 3);
    `checkh(q[2], 1);
    // A new key is allocated once, by the copy-out (IEEE 1800-2023 7.8.7)
    inc(a[a.num() + 10]);
    `checkh(a.num(), 2);
    `checkh(a[11], 1);
    // Through a class handle
    h.q.push_back(4);
    inc(h.q[0]);
    `checkh(h.q[0], 5);
    begin
      // A bounded queue, appended to once when not full
      int bq[$:2];
      bq = '{1, 2};
      inc(bq[bq.size()]);
      `checkh(bq.size(), 3);
      `checkh(bq[2], 1);
    end
    begin
      // A string key, a nested queue, a structure member and a fixed array element
      int sa[string];
      int qq[$][$];
      pair_t pq[$];
      int f[2];
      inc(sa["k"]);
      `checkh(sa.num(), 1);
      `checkh(sa["k"], 1);
      qq = '{'{5}};
      inc(qq[0][qq[0].size()]);
      `checkh(qq[0].size(), 2);
      `checkh(qq[0][1], 1);
      pq = '{'{f: 1, g: 7}};
      inc(pq[0].f);
      `checkh(pq[0].f, 2);
      `checkh(pq[0].g, 7);
      f = '{3, 4};
      inc(f[1]);
      `checkh(f[1], 5);
    end
    begin
      // String elements, whose actuals are converted to strings
      string sq[$];
      string sa[int];
      string sw[*];
      sq = '{"a"};
      app(sq[0]);
      `checks(sq[0], "ab");
      app(sq[sq.size()]);
      `checkh(sq.size(), 2);
      `checks(sq[1], "b");
      put(sq[0]);
      `checks(sq[0], "z");
      sa[3] = "x";
      app(sa[3]);
      `checks(sa[3], "xb");
      app(sa[7]);
      `checkh(sa.num(), 2);
      `checks(sa[7], "b");
      put(sa[3]);
      `checks(sa[3], "z");
      put(sw[5]);
      `checks(sw[5], "z");
      h.s = '{"h"};
      app(h.s[0]);
      `checks(h.s[0], "hb");
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
