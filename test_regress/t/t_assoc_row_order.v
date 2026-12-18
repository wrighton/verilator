// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Fixed-size array values of associative arrays are assigned and compared by the
// left-to-right order of their elements (IEEE 1800-2023 7.6, 7.4.6)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input int pi[int][1:0],
    output int po[int][1:0]
);
  always_comb begin
    po = pi;
    po[9] = '{pi[3][1] + 100, pi[3][0] + 100};
  end
endmodule

module t;
  // Test: assignment and equality
  initial begin
    int a[int][0:1];
    int b[int][1:0];
    int c[int][1:0];
    a[3] = '{31, 42};
    b = a;
    `checkd(b[3][1], 31);
    `checkd(b[3][0], 42);
    if (b != a) `stop;
    c[3] = '{31, 42};
    if (c != a) `stop;
    c[3] = '{42, 31};
    if (c == a) `stop;
  end

  // Test: wildcard index
  initial begin
    int a[*][0:1];
    int b[*][1:0];
    a[4'd2] = '{7, 8};
    b = a;
    `checkd(b[4'd2][1], 7);
    `checkd(b[4'd2][0], 8);
    if (b != a) `stop;
    b[4'd2] = '{8, 7};
    if (b == a) `stop;
  end

  // Test: rows of rows, only the outer one reversed, with string keys
  initial begin
    int a[string][0:1][2:3];
    int b[string][1:0][2:3];
    a["k"] = '{'{1, 2}, '{3, 4}};
    b = a;
    `checkd(b["k"][1][2], 1);
    `checkd(b["k"][1][3], 2);
    `checkd(b["k"][0][2], 3);
    `checkd(b["k"][0][3], 4);
  end

  // Test: associative array of associative arrays
  initial begin
    int a[int][string][0:1];
    int b[int][string][1:0];
    a[1]["x"] = '{9, 10};
    b = a;
    `checkd(b[1]["x"][1], 9);
    `checkd(b[1]["x"][0], 10);
  end

  // Test: typedef rows
  typedef int asc_t[0:1];
  typedef int desc_t[1:0];
  initial begin
    asc_t a[int];
    desc_t b[int];
    a[0] = '{11, 12};
    b = a;
    `checkd(b[0][1], 11);
    `checkd(b[0][0], 12);
  end

  // Test: default value
  initial begin
    int a[int][0:1];
    int b[int][1:0];
    a = '{default: '{5, 6}};
    a[1] = '{13, 14};
    b = a;
    `checkd(b[1][1], 13);
    `checkd(b[1][0], 14);
    `checkd(b[2][1], 5);
    `checkd(b[2][0], 6);
  end

  // Test: fixed-size array of associative arrays, into one and into a queue
  initial begin
    int a[0:1][int][0:1];
    int b[0:1][int][1:0];
    int q[$][int][1:0];
    a[1][5] = '{15, 16};
    a[0][2] = '{17, 18};
    b = a;
    `checkd(b[1][5][1], 15);
    `checkd(b[1][5][0], 16);
    q = a;
    `checkd(q[1][5][1], 15);
    `checkd(q[1][5][0], 16);
    `checkd(q[0][2][1], 17);
    `checkd(q[0][2][0], 18);
  end

  // Test: unpacked array concatenation item
  typedef asc_t asc_assoc_t[int];
  typedef desc_t desc_assoc_t[int];
  initial begin
    asc_assoc_t a[][0:0];
    desc_assoc_t b[$][0:0];
    a = new[1];
    a[0][0][-2] = '{31, 42};
    b = {a};
    `checkd(b[0][0][-2][1], 31);
    `checkd(b[0][0][-2][0], 42);
  end
  initial begin
    int a[][int][0:1];
    int b[$][int][1:0];
    a = new[1];
    a[0][3] = '{33, 34};
    b = {a};
    `checkd(b[0][3][1], 33);
    `checkd(b[0][3][0], 34);
  end

  // Test: dynamic array of associative arrays into a fixed-size array
  initial begin
    int a[][int][0:1];
    int b[0:1][int][1:0];
    a = new[2];
    a[0][3] = '{19, 20};
    b = a;
    `checkd(b[0][3][1], 19);
    `checkd(b[0][3][0], 20);
  end

  // Test: only the fixed-size dimension above the associative arrays reversed
  initial begin
    int a[0:1][int];
    int b[1:0][int];
    a[0][5] = 21;
    b = a;
    `checkd(b[1][5], 21);
  end

  // Test: input and output arguments
  function automatic int first(input int x[int][1:0]);
    return x[3][1];
  endfunction
  function automatic void fill(output int x[int][1:0]);
    x[6] = '{61, 62};
  endfunction
  function automatic int qfirst(input int x[0:0][int][1:0]);
    return x[0][4][1];
  endfunction
  function automatic void qfill(output int x[$][int][1:0]);
    int e[int][1:0];
    e[4] = '{41, 42};
    x = {e};
  endfunction
  initial begin
    int a[int][0:1];
    a[3] = '{31, 42};
    `checkd(first(a), 31);
    fill(a);
    `checkd(a[6][0], 61);
    `checkd(a[6][1], 62);
  end
  initial begin
    int d[][int][0:1];
    int f[0:0][int][0:1];
    d = new[1];
    d[0][4] = '{51, 52};
    `checkd(qfirst(d), 51);
    qfill(f);
    `checkd(f[0][4][0], 41);
    `checkd(f[0][4][1], 42);
  end

  // Test: input and output ports
  int pa[int][0:1];
  int pb[int][0:1];
  sub u_sub (
      .pi(pa),
      .po(pb)
  );
  initial begin
    pa[3] = '{81, 82};
    #1;
    `checkd(pb[3][0], 81);
    `checkd(pb[3][1], 82);
    `checkd(pb[9][0], 181);
    `checkd(pb[9][1], 182);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
