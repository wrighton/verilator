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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
