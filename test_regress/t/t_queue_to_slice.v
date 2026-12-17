// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assigning a queue to a slice of a fixed-size array, of many elements, reads the queue when the
// assignment is executed (IEEE 1800-2023 7.6, 10.4)
module t;
  localparam int N = 1024;

  // Queue of n rows {base + 10 * i + 1, base + 10 * i + 2}
  function automatic void fill(ref int q[$][0:1], input int n, input int base);
    q.delete();
    for (int i = 0; i < n; ++i) q.push_back('{base + i * 10 + 1, base + i * 10 + 2});
  endfunction

  // Test: rows in the other direction, beside an element outside the slice
  initial begin
    int q[$][0:1];
    int a[0:N][1:0];
    int base;
    base = $urandom_range(5, 5);
    fill(q, N, base);
    a[0] = '{77, 78};
    a[1:N] = q;
    for (int i = 0; i < N; ++i) begin
      `checkd(a[i+1][1], base + i * 10 + 1);
      `checkd(a[i+1][0], base + i * 10 + 2);
    end
    `checkd(a[0][1], 77);
    `checkd(a[0][0], 78);
  end

  // Test: rows in the same direction, to a descending slice with nonzero bounds
  initial begin
    int q[$][0:1];
    int a[N+1:1][0:1];
    int base;
    base = $urandom_range(7, 7);
    fill(q, N, base);
    a[N+1] = '{77, 78};
    a[N:1] = q;
    for (int i = 0; i < N; ++i) begin
      `checkd(a[N-i][0], base + i * 10 + 1);
      `checkd(a[N-i][1], base + i * 10 + 2);
    end
    `checkd(a[N+1][0], 77);
  end

  // Test: either arm of a condition, chosen each time the assignment is executed
  initial begin
    int q[$][0:1];
    int q2[$][0:1];
    int a[0:N][1:0];
    bit c;
    int n_it;
    n_it = $urandom_range(4, 4);
    fill(q, N, 0);
    fill(q2, N, 50000);
    a[0] = '{77, 78};
    for (int it = 0; it < n_it; ++it) begin
      c = it[0];
      a[1:N] = c ? q : q2;
      for (int i = 0; i < N; ++i) begin
        `checkd(a[i+1][1], (c ? 0 : 50000) + i * 10 + 1);
        `checkd(a[i+1][0], (c ? 0 : 50000) + i * 10 + 2);
      end
    end
    `checkd(a[0][1], 77);
  end

  // Test: rows of one, four and five elements, in the same and the other direction
  initial begin
    int q1[$][0:0];
    int q4[$][0:3];
    int q5[$][1:5];
    int a1[0:N][0:0];
    int a4[0:N][0:3];
    int r4[0:N][3:0];
    int a5[0:N][1:5];
    int r5[0:N][5:1];
    for (int i = 0; i < N; ++i) begin
      q1.push_back('{i + $urandom_range(1, 1)});
      q4.push_back('{i * 10 + 1, i * 10 + 2, i * 10 + 3, i * 10 + 4});
      q5.push_back('{i * 10 + 1, i * 10 + 2, i * 10 + 3, i * 10 + 4, i * 10 + 5});
    end
    a1[0] = '{77};
    a1[1:N] = q1;
    a4[1:N] = q4;
    r4[1:N] = q4;
    a5[1:N] = q5;
    r5[1:N] = q5;
    for (int i = 0; i < N; ++i) begin
      `checkd(a1[i+1][0], i + 1);
      `checkd(a4[i+1][0], i * 10 + 1);
      `checkd(a4[i+1][3], i * 10 + 4);
      `checkd(r4[i+1][3], i * 10 + 1);
      `checkd(r4[i+1][0], i * 10 + 4);
      `checkd(a5[i+1][1], i * 10 + 1);
      `checkd(a5[i+1][5], i * 10 + 5);
      `checkd(r5[i+1][5], i * 10 + 1);
      `checkd(r5[i+1][1], i * 10 + 5);
    end
    `checkd(a1[0][0], 77);
  end

  // Test: a source that pops a queue of queues is evaluated once, giving the row it popped
  typedef int ints_t[$];
  initial begin
    ints_t qq[$];
    ints_t row;
    int a[0:3];
    row = '{11, 12};
    qq.push_back(row);
    row = '{13, 14};
    qq.push_back(row);
    a[1:2] = qq.pop_front();
    `checkd(qq.size(), 1);
    `checkd(a[1], 11);
    `checkd(a[2], 12);
    `checkd(qq[0][0], 13);
    `checkd(qq[0][1], 14);
  end

  // Test: an intra-assignment delay reads the queue before the delay, and writes after it
  bit dly_done = 0;
  initial begin
    int q[$][0:1];
    int a[0:N][1:0];
    bit written;
    written = 0;
    fill(q, N, 0);
    a[1] = '{-7, -8};
    fork
      begin
        a[1:N] = #2 q;
        written = 1;
      end
      begin
        #1;
        `checkd(written, 0);
        `checkd(a[1][1], -7);
        q[0][0] = -1;
      end
    join
    `checkd(written, 1);
    `checkd($time, 2);
    `checkd(a[1][1], 1);
    `checkd(a[N][0], (N - 1) * 10 + 2);
    dly_done = 1;
  end

  // Test: a nonblocking assignment reads the queue when it is executed, and writes in the
  // nonblocking assignment region
  bit clk = 0;
  bit nba_done = 0;
  int nq[$][0:1];
  int na[0:N][1:0];
  always @(posedge clk) na[1:N] <= nq;
  initial begin
    fill(nq, N, 0);
    na[1] = '{-7, -8};
    #1 clk = 1;
    #0;
    `checkd(na[1][1], -7);
    nq[0][0] = -2;
    @(na[1][1]);
    `checkd(na[1][1], 1);
    `checkd(na[N][0], (N - 1) * 10 + 2);
    nba_done = 1;
  end

  initial begin
    #3;
    `checkd(dly_done, 1);
    `checkd(nba_done, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
