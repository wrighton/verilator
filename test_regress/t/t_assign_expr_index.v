// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The value of an assignment in an expression is the value assigned, cast to the type of the
// target (IEEE 1800-2023 11.3.6), with the target's index evaluated once

// verilator lint_off ASSIGNEQEXPR
module t;
  int calls;
  function automatic int f(int x);
    ++calls;
    return x;
  endfunction

  // Recursion, each call with its own value
  function automatic int sumDown(int d);
    int loc[8];
    if (d == 0) return 0;
    return (loc[d-1] = d) + sumDown(d - 1);
  endfunction

  // A call writing a variable an index reads
  int armCond;
  function automatic int armClear();
    armCond = 0;
    return 2;
  endfunction

  // A combinational block
  int cv[4];
  int ci;
  int cin;
  int cy;
  always_comb begin
    cv = '{default: 0};
    cy = (cv[ci] = cin + 1);
  end

  // verilator lint_off WIDTHTRUNC
  // verilator lint_off WIDTHEXPAND
  initial begin
    int v[4];
    int c[4];
    byte b8[4];
    logic [3:0] n4[4];
    int q[$];
    int aa[string];
    real r[2];
    real rr;
    bit [69:0] w[3];
    bit [69:0] ww;
    int k;
    int n;
    int y;

    v = '{default: 0};
    k = 0;
    y = (v[k++] = 3);
    `checkd(y, 3);
    `checkd(k, 1);
    `checkd(v[0], 3);

    v = '{default: 0};
    calls = 0;
    y = (v[f(1)] = 4);
    `checkd(y, 4);
    `checkd(calls, 1);
    `checkd(v[1], 4);

    v = '{default: 0};
    k = 0;
    y = (v[k++] += 3);
    `checkd(y, 3);
    `checkd(k, 1);
    `checkd(v[0], 3);

    v = '{2, 0, 0, 0};
    calls = 0;
    y = (v[f(0)] *= 5);
    `checkd(y, 10);
    `checkd(calls, 1);

    // An index reading the target
    c = '{default: 0};
    k = 0;
    y = (c[c[k]] = 1);
    `checkd(y, 1);
    `checkd(c[0], 1);

    // Out of range: no write, the value still the value assigned
    v = '{default: 0};
    k = 9;
    y = (v[k] = 5);
    `checkd(y, 5);
    y = (v[k] += 2);
    `checkd(y, 2);
    `checkd(v[0] + v[1] + v[2] + v[3], 0);

    // Cast to the target's type
    k = 1;
    y = (b8[k] = 300);
    `checkd(y, 44);
    y = (n4[k] = 5'h1f);
    `checkd(y, 15);

    // Queue, associative array, real and wide targets
    q = '{0, 0, 0};
    k = 0;
    y = (q[k++] = 8);
    `checkd(y, 8);
    `checkd(k, 1);
    k = 0;
    y = (aa[$sformatf("k%0d", k++)] = 6);
    `checkd(y, 6);
    `checkd(k, 1);
    `checkd(aa.num(), 1);
    k = 0;
    rr = (r[k++] = 2.5);
    `checkr(rr, 2.5);
    `checkd(k, 1);
    k = 0;
    ww = (w[k++] = 70'h2a_5555_aaaa_5555_aaaa);
    `checkh(ww, 70'h2a_5555_aaaa_5555_aaaa);
    `checkh(w[0], 70'h2a_5555_aaaa_5555_aaaa);
    `checkd(k, 1);

    // Right to left, each call once
    v = '{default: 0};
    c = '{default: 0};
    calls = 0;
    k = 0;
    y = (v[k++] = (c[f(2)] = f(7)));
    `checkd(y, 7);
    `checkd(calls, 2);
    `checkd(v[0], 7);
    `checkd(c[2], 7);

    // Not evaluated where it was not
    k = 0;
    if ((k > 5) && ((v[k++] = 1) == 1)) `stop;
    `checkd(k, 0);
    y = (k == 0) ? 2 : (v[k++] = 3);
    `checkd(y, 2);
    `checkd(k, 0);
    v = '{1, 2, 0, 4};
    c = '{default: 9};
    k = 0;
    n = 0;
    while ((c[n++] = v[k++]) != 0);
    `checkd(n, 3);
    `checkd(c[2], 0);
    `checkd(c[3], 9);

    // Indexed by an item of an array method's 'with' clause
    begin
      int qq[$];
      int ar[4];
      int found[$];
      qq = '{1, 2, 3};
      ar = '{default: 0};
      found = qq.find with ((ar[item] = item + 10) > 11);
      `checkd(found.size(), 2);
      `checkd(ar[1] + ar[2] + ar[3], 36);
    end

    `checkd(sumDown(5), 15);
    fork
      y = sumDown(3);
      k = sumDown(4);
    join
    `checkd(y, 6);
    `checkd(k, 10);

    ci = 2;
    cin = 4;
    #1;
    `checkd(cy, 5);
    `checkd(cv[2], 5);
    ci = 7;
    cin = 9;
    #1;
    `checkd(cy, 10);
    `checkd(cv[0] + cv[1] + cv[2] + cv[3], 0);

    // A constant select past the end of a queue: the value assigned
    begin
      int q[$];
      int qx;
      q = '{1, 2};
      qx = (q[7] = 5);
      `checkd(qx, 5);
    end

    // A call in an arm of '?:' writing its condition's variable: one element
    begin
      int a[8];
      int x;
      a = '{default: 0};
      armCond = 1;
      x = (a[armCond ? armClear() : 3] += 4);
      `checkd(x, 4);
      `checkd(a[2], 4);
      `checkd(a[3], 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
