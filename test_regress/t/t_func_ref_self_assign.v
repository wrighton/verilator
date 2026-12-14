// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assigning a queue, dynamic or associative array to itself outdates references to its elements,
// which keep their values (IEEE 1800-2023 7.10.3, 13.5.2)

module t;
  task automatic watch(const ref int e, output int last);
    #10;
    last = e;
  endtask

  typedef struct {
    int q[$];
    int k;
  } sq_t;

  int q[$];
  int d[];
  int a[int];
  sq_t s;
  int fq[2][$];
  int last[5];
  initial begin
    q = '{11, 31};
    d = '{11, 31};
    a[1] = 31;
    s.q = '{11, 31};
    fq[1] = '{11, 31};
    fork
      watch(q[1], last[0]);
      watch(d[1], last[1]);
      watch(a[1], last[2]);
      watch(s.q[1], last[3]);
      watch(fq[1][1], last[4]);
    join_none
    #1;
    q = q;
    d = d;
    a = a;
    s = s;
    fq = fq;
    q[1] = 54;
    d[1] = 54;
    a[1] = 54;
    s.q[1] = 54;
    fq[1][1] = 54;
    #15;
    `checkd(last[0], 31);
    `checkd(last[1], 31);
    `checkd(last[2], 31);
    `checkd(last[3], 31);
    `checkd(last[4], 31);
    // The values are kept
    `checkd(q[0], 11);
    `checkd(a.size(), 1);
  end

  // A write through an outdated reference does not reach the array
  task automatic poke(ref int e);
    #10;
    e = 72;
  endtask
  int pq[$];
  initial begin
    pq = '{11, 31};
    fork
      poke(pq[1]);
    join_none
    #1;
    pq = pq;
    pq[1] = 54;
    #15;
    `checkd(pq[1], 54);
  end

  // A loop over an associative array assigned to itself in it visits each key once
  int am[int];
  int amlast;
  initial begin
    int n;
    for (int k = 1; k <= 40; ++k) am[k] = k;
    am[51] = 51;
    fork
      watch(am[51], amlast);
    join_none
    #1;
    n = 0;
    foreach (am[k]) begin
      if (k == 17) am = am;
      ++n;
    end
    `checkd(n, 41);
  end

  // A function reading a reference argument to an element of an array it assigns to itself
  int gq[$];
  function automatic int fget(const ref int x);
    gq = gq;
    return x;
  endfunction
  initial begin
    gq = '{5, 6};
    `checkd(fget(gq[1]), 6);
  end

  initial begin
    #30;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
