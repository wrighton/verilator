// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A real index of an array, and a real position of a slice, is rounded to an integer, a tie away
// from zero (IEEE 1800-2023 6.12.1), whatever the array's bounds. Out of bounds, it reads the
// default value and writes nothing (IEEE 1800-2023 7.4.6). Each element holds its index plus 1000.

module t;
  // verilator lint_off REALCVT
  typedef int arr_t[-3:1];
  typedef real idx_t;
  int az[0:4];
  int an[-3:3];
  int ad[2:-4];
  int ap[9:3];
  int as[-2:1];
  int au[3:6];
  arr_t at;
  int a2[-2:1][3:6];
  real r;
  idx_t rt;
  int q[$];
  localparam real P = -1.5;

  task init;
    foreach (az[i]) az[i] = i + 1000;
    foreach (an[i]) an[i] = i + 1000;
    foreach (ad[i]) ad[i] = i + 1000;
    foreach (ap[i]) ap[i] = i + 1000;
    foreach (as[i]) as[i] = i + 1000;
    foreach (au[i]) au[i] = i + 1000;
    foreach (at[i]) at[i] = i + 1000;
    foreach (a2[i, j]) a2[i][j] = i * 10 + j + 1000;
  endtask

  // The element of index 'n' of an array from 'lo' to 'hi'
  function automatic int elem(int n, int lo, int hi);
    return n >= lo && n <= hi ? n + 1000 : 0;
  endfunction

  // Check each array at the real 'v', which rounds to 'n'
  task check(real v, int n);
    int s[2];
    int e[2];
    init();
    #1;
    r = v;
    rt = v;
    #1;
    `checkd(az[r], elem(n, 0, 4));
    `checkd(an[r], elem(n, -3, 3));
    `checkd(ad[r], elem(n, -4, 2));
    `checkd(ap[r], elem(n, 3, 9));
    `checkd(as[r], elem(n, -2, 1));
    `checkd(au[r], elem(n, 3, 6));
    `checkd(an[r*1.0], elem(n, -3, 3));
    `checkd(at[rt], elem(n, -3, 1));
    `checkd(a2[r][4.5], n >= -2 && n <= 1 ? n * 10 + 1005 : 0);
    `checkd(a2[-1.5][r], n >= 3 && n <= 6 ? n + 980 : 0);
    // Also partly out of bounds, as at the integer position
    s = an[r+:2];
    e = an[n+:2];
    `checkd(s[0], e[0]);
    `checkd(s[1], e[1]);
    s = ad[r-:2];
    e = ad[n-:2];
    `checkd(s[0], e[0]);
    `checkd(s[1], e[1]);
    if (n >= -3 && n < 3) begin
      s = an[r+:2];
      `checkd(s[0], n + 1000);
      `checkd(s[1], n + 1001);
      q = {>>{an with [r +: 2]}};
      `checkd(q.size(), 2);
      `checkd(q[0], n + 1000);
      `checkd(q[1], n + 1001);
    end
    if (n >= -4 && n < 2) begin
      s = ad[r+:2];
      `checkd(s[0], n + 1001);
      `checkd(s[1], n + 1000);
    end
    if (n > -4 && n <= 2) begin
      s = ad[r-:2];
      `checkd(s[0], n + 1000);
      `checkd(s[1], n + 999);
    end
    if (n >= -3 && n <= 3) begin
      q = '{5};
      {>>{an with [r]}} = q;
      `checkd(an[n], 5);
    end
    an[r] = 7;
    ap[r] = 8;
    for (int i = -3; i <= 3; ++i) `checkd(an[i], i == n ? 7 : i + 1000);
    for (int i = 3; i <= 9; ++i) `checkd(ap[i], i == n ? 8 : i + 1000);
  endtask

  initial begin
    check(-4.5, -5);
    check(-3.5, -4);
    check(-2.5, -3);
    check(-1.5, -2);
    check(-1.4, -1);
    check(-0.5, -1);
    check(-0.4, 0);
    check(0.4, 0);
    check(0.5, 1);
    check(1.5, 2);
    check(2.5, 3);
    check(3.4, 3);
    check(4.5, 5);
    check(8.6, 9);
    check(9.5, 10);
  end

  // Constant index
  int cn[-3:3];
  int cp[9:3];
  int cr[-2:1];
  int cu[3:6];
  int cs[2];
  int cq[$];
  initial begin
    foreach (cn[i]) cn[i] = i + 1000;
    foreach (cp[i]) cp[i] = i + 1000;
    foreach (cr[i]) cr[i] = i + 1000;
    foreach (cu[i]) cu[i] = i + 1000;
    `checkd(cn[-1.5], 998);
    `checkd(cn[-0.5], 999);
    `checkd(cn[2.4], 1002);
    `checkd(cn[P], 998);
    `checkd(cp[3.5], 1004);
    `checkd(cp[8.5], 1009);
    `checkd(cr[-1.5], 998);
    `checkd(cr[-0.5], 999);
    `checkd(cu[2.5], 1003);
    cs = cn[-1.5+:2];
    `checkd(cs[0], 998);
    `checkd(cs[1], 999);
    cs = cp[4.5-:2];
    `checkd(cs[0], 1005);
    `checkd(cs[1], 1004);
    cs = cn[-1.5:-0.6];
    `checkd(cs[0], 998);
    `checkd(cs[1], 999);
    cs = cp[4.5:3.6];
    `checkd(cs[0], 1005);
    `checkd(cs[1], 1004);
    cs = cn[0+:1.6];
    `checkd(cs[0], 1000);
    `checkd(cs[1], 1001);
    cq = {>>{cn with [0.6:1.6]}};
    `checkd(cq.size(), 2);
    `checkd(cq[0], 1001);
    `checkd(cq[1], 1002);
    cq = {>>{cn with [0 +: 1.6]}};
    `checkd(cq.size(), 2);
    cq = '{4, 5};
    {>>{cn with [0.6:1.6]}} = cq;
    `checkd(cn[1], 4);
    `checkd(cn[2], 5);
    cn[1] = 1001;
    cn[2] = 1002;
    cq = '{6};
    {>>{cn with [-2.5]}} = cq;
    `checkd(cn[-3], 6);
    cn[-0.5] = 7;
    cp[5.5] = 8;
    for (int i = -2; i <= 3; ++i) `checkd(cn[i], i == -1 ? 7 : i + 1000);
    for (int i = 3; i <= 9; ++i) `checkd(cp[i], i == 6 ? 8 : i + 1000);
  end

  // An untyped formal argument has the type of its actual argument (IEEE 1800-2023 16.8.1)
  bit clk;
  int fz[0:4];
  int fn[-3:3];
  real neg = -1.5;
  real pos = 2.5;
  int two = 2;
  byte narrow = -2;
  int passes;
  int stables;
  property prop_zero(x, n);
    @(posedge clk) fz[x] == n + 1000;
  endproperty
  property prop_low(x, n);
    @(posedge clk) fn[x] == n + 1000;
  endproperty
  property prop_stable(x);
    @(posedge clk) ##1 $stable(
        fz[x]
    ) && $stable(
        fn[x]
    );
  endproperty
  sequence seq_zero(x, n); fz[x] == n + 1000; endsequence
  sequence seq_low(x, n); fn[x] == n + 1000; endsequence
  assert property (prop_zero(pos, 3)) passes++;
  else `stop;
  assert property (prop_zero(two, 2)) passes++;
  else `stop;
  assert property (prop_low(neg, -2)) passes++;
  else `stop;
  assert property (prop_low(two, 2)) passes++;
  else `stop;
  assert property (prop_low(narrow, -2)) passes++;
  else `stop;
  assert property (prop_stable(two)) stables++;
  else `stop;
  assert property (prop_stable(pos)) stables++;
  else `stop;
  assert property (@(posedge clk) seq_zero(pos, 3)) passes++;
  else `stop;
  assert property (@(posedge clk) seq_zero(two, 2)) passes++;
  else `stop;
  assert property (@(posedge clk) seq_low(neg, -2)) passes++;
  else `stop;
  assert property (@(posedge clk) seq_low(two, 2)) passes++;
  else `stop;
  assert property (@(posedge clk) seq_low(narrow, -2)) passes++;
  else `stop;
  initial begin
    foreach (fz[i]) fz[i] = i + 1000;
    foreach (fn[i]) fn[i] = i + 1000;
    repeat (6) #1 clk = ~clk;
  end
  final begin
    `checkd(passes, 30);
    `checkd(stables, 4);
  end
  // verilator lint_on REALCVT
endmodule
