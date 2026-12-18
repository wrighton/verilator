// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Fixed-size array elements of dynamic arrays, queues and associative arrays are assigned and
// compared by the left-to-right order of their own elements (IEEE 1800-2023 7.6)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Subroutines of classes are not inlined
class Holder;
  int m_rows[int][1:0];
  int m_queue[$][1:0];
  function new(input int x[int][1:0]);
    m_rows = x;
  endfunction
  function void put(input int x[$][1:0]);
    m_queue = x;
  endfunction
  function void get(output int x[int][1:0]);
    x = m_rows;
  endfunction
  function void append(inout int x[$][1:0]);
    x.push_back('{9, 8});
  endfunction
endclass

// Reads elements and indices of its ports
module reads (
    input int pa[int][1:0],
    input int pq[$][1:0],
    input int index,
    input int column,
    input bit all,
    output int elem,
    output int qelem,
    output int count,
    output longint sum
);
  assign elem = pa[index][column];
  assign qelem = pq[index][column];
  assign count = pa.num() + pq.size();
  always @(posedge all) begin
    int last;
    int prev;
    int next;
    sum = 0;
    foreach (pa[i]) sum = sum + 64'(pa[i][1]) - 64'(pa[i][0]);
    void'(pa.last(last));
    prev = last;
    void'(pa.prev(prev));
    if (pa.exists(last) && !pa.exists(last + 1)) sum = sum + 64'(last - prev);
    if (pa.first(next) != 0) do sum = sum + 1; while (pa.next(next) != 0);
    for (int i = 0; i + 1 < pq.size(); ++i) begin
      automatic int part[$][1:0] = pq[i:i+1];
      sum = sum + 64'(part[1][1]) - 64'(part[0][1]);
      void'(pa.first(next));
    end
  end
endmodule

// Parameter values are converted too
module params #(
    parameter int A[int][1:0] = '{0: '{0, 0}},
    parameter int Q[$][1:0] = '{'{0, 0}}
);
  initial begin
    #1;
    `checkd(A[3][1], 10);
    `checkd(A[4][0], 2);
    `checkd(Q.size(), 2);
    `checkd(Q[1][1], 40);
  end
endmodule

module sub (
    input int pi[int][1:0],
    output int po[int][1:0]
);
  always_comb begin
    po = pi;
    po[9] = '{pi[3][1] + 100, pi[3][0] + 100};
  end
endmodule

// Rows of an equivalent type, as an element of a parameter's value
module param_item #(
    parameter int P[$][][1:0] = '{'{'{0, 0}}}
);
  initial begin
    #1;
    `checkd(P[0][0][1], 3);
    `checkd(P[0][1][0], 6);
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
    `checkd(b == a, 1'b1);
    c[3] = '{31, 42};
    `checkd(c == a, 1'b1);
    c[3] = '{42, 31};
    `checkd(c == a, 1'b0);
  end

  // Test: wildcard index
  initial begin
    int a[*] [0:1];
    int b[*] [1:0];
    a[4'd2] = '{7, 8};
    b = a;
    `checkd(b[4'd2][1], 7);
    `checkd(b[4'd2][0], 8);
    `checkd(b == a, 1'b1);
    b[4'd2] = '{8, 7};
    `checkd(b == a, 1'b0);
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

  // Test: output argument of a fixed-size array into a dynamic array and a queue
  function automatic void ffill(output int x[0:0][int][0:1]);
    x[0][4] = '{71, 72};
  endfunction
  function automatic void rfill(output int x[0:0][0:1]);
    x[0] = '{73, 74};
  endfunction
  initial begin
    int d[][int][1:0];
    int q[$][1:0];
    ffill(d);
    `checkd(d[0][4][1], 71);
    `checkd(d[0][4][0], 72);
    rfill(q);
    `checkd(q[0][1], 73);
    `checkd(q[0][0], 74);
  end

  // Test: arguments of subroutines that are not inlined
  function automatic int recurse(input int x[int][1:0], input int n);
    if (n == 0) return x[3][1];
    return recurse(x, n - 1);
  endfunction
  initial begin
    int a[int][0:1];
    int c[int][0:1];
    int q[$][0:1];
    Holder h;
    a[3] = '{31, 42};
    h = new(a);
    `checkd(h.m_rows[3][1], 31);
    `checkd(h.m_rows[3][0], 42);
    h.get(c);
    `checkd(c[3][0], 31);
    `checkd(c[3][1], 42);
    `checkd(recurse(a, 2), 31);
    q.push_back('{32, 43});
    h.put(q);
    `checkd(h.m_queue[0][1], 32);
    `checkd(h.m_queue[0][0], 43);
    h.append(q);
    `checkd(q[0][0], 32);
    `checkd(q[1][0], 9);
    `checkd(q[1][1], 8);
  end

  // Test: dynamic arrays and queues, also bounded, and there and back
  initial begin
    int a[][0:1];
    int b[$][1:0];
    int c[$:3][0:1];
    int d[][1:0];
    int e[][1:0];
    a = new[2];
    a[0] = '{1, 2};
    a[1] = '{3, 4};
    b = a;
    `checkd(b[0][1], 1);
    `checkd(b[1][0], 4);
    e = b;
    `checkd(e == a, 1'b1);
    e[1] = '{4, 3};
    `checkd(e == a, 1'b0);
    c = b;
    `checkd(c[0][0], 1);
    `checkd(c[1][1], 4);
    d = new[3] (a);
    `checkd(d[1][1], 3);
    `checkd(d[1][0], 4);
    `checkd(d[2][1], 0);
    b = {b, a};
    `checkd(b.size(), 4);
    `checkd(b[2][1], 1);
    `checkd(b[2][0], 2);
  end

  // Test: arrays of several kinds holding each other
  initial begin
    int a[0:1][$][0:1];
    int b[1:0][$][1:0];
    int c[string][$][0:1];
    int d[string][$][1:0];
    int e[$][int][0:1];
    int f[$][int][1:0];
    int g[0:0][$][1:0];
    int h[][$][0:1];
    a[0].push_back('{1, 2});
    a[1].push_back('{3, 4});
    b = a;
    `checkd(b[1][0][1], 1);
    `checkd(b[0][0][0], 4);
    c["k"].push_back('{5, 6});
    d = c;
    `checkd(d["k"][0][1], 5);
    `checkd(d["k"][0][0], 6);
    e.push_back('{7: '{8, 9}});
    f = e;
    `checkd(f[0][7][1], 8);
    `checkd(f[0][7][0], 9);
    h = new[1];
    h[0].push_back('{10, 11});
    g = h;
    `checkd(g[0][0][1], 10);
    `checkd(g[0][0][0], 11);
  end

  // Test: unpacked array concatenation item that is an element
  initial begin
    int a[int][0:1];
    int b[$][int][1:0];
    int c[$][0:1];
    int d[$][$][1:0];
    a[5] = '{12, 13};
    b = {a};
    b = {b, a};
    `checkd(b.size(), 2);
    `checkd(b[0][5][1], 12);
    `checkd(b[1][5][0], 13);
    c.push_back('{14, 15});
    d = {c};
    `checkd(d[0][0][1], 14);
    `checkd(d[0][0][0], 15);
  end

  // Test: comparison in an event control and a wait statement
  int ea[int][0:1];
  int eb[int][1:0];
  int changes = 0;
  int waits = 0;
  always @(ea == eb)++changes;
  initial begin
    wait (ea != eb);
    `checkd($time, 2);
    ++waits;
    wait (ea == eb);
    `checkd($time, 4);
    ++waits;
  end
  initial begin
    #2 ea[3] = '{5, 6};
    #2 eb[3] = '{5, 6};
  end

  // Test: parameters
  typedef int up_t[0:1];
  typedef int down_t[1:0];
  localparam up_t PA[int] = '{3: '{10, 20}, default: '{1, 2}};
  localparam down_t PB[int] = PA;
  localparam up_t PW[*] = '{3: '{10, 20}};
  localparam down_t PX[*] = PW;
  localparam up_t PD[] = '{'{30, 31}, '{40, 41}};
  localparam down_t PE[] = PD;
  localparam up_t PF[0:1] = '{'{50, 51}, '{60, 61}};
  localparam up_t PQ[$] = {PD, PF};
  localparam down_t PR[$] = PQ;
  localparam up_t PN[0:1][$] = '{'{'{1, 2}}, '{'{3, 4}, '{5, 6}}};
  localparam down_t PO[1:0][$] = PN;
  localparam up_t PT[$][$] = '{PF, PF};
  localparam down_t PU[$][$] = PT;
  // A queue in place of a dynamic array
  localparam up_t PH[int][$] = '{7: '{'{80, 81}}};
  localparam down_t PI[int][] = PH;
  localparam up_t PJ[*] [$] = '{7: '{'{82, 83}}};
  localparam down_t PK[*] [] = PJ;
  localparam up_t PL[0:0][$:3] = '{'{'{84, 85}}};
  localparam down_t PM[0:0][] = PL;
  localparam up_t PV[$:0] = '{'{70, 71}};
  localparam up_t PG[$] = '{'{30, 31}, '{40, 41}};
  localparam up_t PZ[$] = {PV, PV};
  localparam down_t PY[$] = PZ;
  localparam down_t QA[$] = {PG, PG};
  localparam bit signed [31:0] RA[$][0:1] = '{'{3, 4}, '{5, 6}};
  param_item #(.P('{RA})) u_param_item ();
  params #(
      .A(PA),
      .Q(PG)
  ) u_params ();
  initial begin
    `checkd(PB[3][1], 10);
    `checkd(PB[3][0], 20);
    `checkd(PB[9][1], 1);
    `checkd(PX[3][1], 10);
    `checkd(PE[1][1], 40);
    `checkd(PR.size(), 4);
    `checkd(PR[1][0], 41);
    `checkd(PR[2][1], 50);
    `checkd(PU[1][1][1], 60);
    `checkd(PI[7][0][1], 80);
    `checkd(PK[7][0][1], 82);
    `checkd(PM[0][0][1], 84);
    `checkd(QA[1][1], 40);
    `checkd(QA[2][0], 31);
    `checkd(PY.size(), 2);
    `checkd(PY[1][1], 70);
    `checkd(PO[1][0][1], 1);
    `checkd(PO[0][1][0], 6);
  end

  // Test: items of a concatenation assigned to a fixed-size array
  initial begin
    int a[int][0:1];
    int b[2][int][1:0];
    int c[2][$][0:1];
    int d[1:0][$][1:0];
    int e[2][int][5:6];
    a[3] = '{1, 2};
    b = {a, a};
    `checkd(b[0][3][1], 1);
    `checkd(b[1][3][0], 2);
    c[0].push_back('{3, 4});
    c[1].push_back('{5, 6});
    d = {c};
    `checkd(d[1][0][1], 3);
    `checkd(d[0][0][0], 6);
    d = {c[1], c[0]};
    `checkd(d[1][0][1], 5);
    `checkd(d[0][0][0], 4);
    e = {a, a};  // Another range in the same direction
    `checkd(e[1][3][5], 1);
  end

  // Test: fixed-size arrays as elements that are dynamic arrays or queues
  initial begin
    typedef int queues_t[$][$][0:1];
    int a[2][0:1];
    int b[1:0][0:1];
    int c[$][$][1:0];
    int d[][][0:1];
    a = '{'{1, 2}, '{3, 4}};
    b = '{'{5, 6}, '{7, 8}};
    c = {a, b};
    `checkd(c.size(), 2);
    `checkd(c[0][0][1], 1);
    `checkd(c[0][1][0], 4);
    `checkd(c[1][0][1], 5);
    d = {a, b};
    `checkd(d[1][0][0], 5);
    c = queues_t'{a};
    `checkd(c == queues_t'{a}, 1'b1);
    `checkd(c[0][1][1], 3);
  end
  initial begin
    int a[1:0];
    int b[0:1];
    int c[2][2:1];
    int d[2][4:5];
    int e[$][];
    int f[$][$][1:2];
    a = '{1, 2};
    b = '{3, 4};
    c = '{'{5, 6}, '{7, 8}};
    d = '{'{9, 10}, '{11, 12}};
    for (int i = 0; i < 2; ++i) begin
      e = {i == 0 ? a : b};
      `checkd(e[0][0], i == 0 ? 1 : 3);
      `checkd(e[0][1], i == 0 ? 2 : 4);
      f = '{i == 0 ? c : d};
      `checkd(f[0][0][1], i == 0 ? 5 : 9);
      `checkd(f[0][1][2], i == 0 ? 8 : 12);
    end
    e = {1 ? a : b};  // A condition folded to a constant
    `checkd(e[0][0], 1);
    f = '{1 ? c : d};
    `checkd(f[0][0][1], 5);
    `checkd(f[0][1][2], 8);
  end
  initial begin
    real a[1:0][0:1];
    real b[$][$][1:0];
    a = '{'{1.5, 2.5}, '{3.5, 4.5}};
    b = {a};
    `checkr(b[0][0][1], 1.5);
    `checkr(b[0][1][0], 4.5);
  end

  // Test: an element that is a fixed-size array written by an output argument
  function automatic void write_rows(output int x[][0:1]);
    x = '{'{1, 2}, '{3, 4}};
  endfunction
  initial begin
    int a[$][2][1:0];
    int b[int][1:0][1:0];
    int c[2][1:0];
    a.push_back(c);
    write_rows(a[0]);
    `checkd(a[0][0][1], 1);
    `checkd(a[0][1][0], 4);
    write_rows(b[5]);
    `checkd(b[5][1][1], 1);
    `checkd(b[5][0][0], 4);
  end
  // Its index is evaluated once
  int index_calls = 0;
  function automatic int next_index();
    ++index_calls;
    return index_calls;
  endfunction
  initial begin
    int a[$][2][1:0];
    int c[2][1:0];
    a = '{c, c, c};
    write_rows(a[next_index()]);
    `checkd(index_calls, 1);
    `checkd(a[1][0][1], 1);
    `checkd(a[1][1][0], 4);
    `checkd(a[2][0][1], 0);
  end

  // Test: a conditional in an assignment pattern with a type
  initial begin
    typedef int rows_t[$][][0:1];
    int a[2][0:1];
    int b[1:0][1:0];
    int c[$][][1:0];
    a = '{'{1, 2}, '{3, 4}};
    b = '{'{5, 6}, '{7, 8}};
    for (int i = 0; i < 2; ++i) begin
      c = rows_t'{i == 0 ? a : b};
      `checkd(c[0][0][1], i == 0 ? 1 : 5);
      `checkd(c[0][1][0], i == 0 ? 4 : 8);
    end
  end

  // Test: elements of an equivalent type
  initial begin
    int a[$][0:1];
    int signed b[$][1:0];
    bit signed [31:0] c[$][1:0];
    bit signed [31:0] d[int][0:1];
    int e[int][1:0];
    a.push_back('{1, 2});
    b = a;
    c = a;
    `checkd(b[0][1], 1);
    `checkd(c[0][0], 2);
    d[1] = '{3, 4};
    e = d;
    `checkd(e[1][1], 3);
  end

  // Test: elements of several types
  initial begin
    string a[$][0:1];
    string b[$][1:0];
    real c[int][3:1];
    real d[int][1:3];
    logic [94:0] e[][0:2];
    logic [94:0] f[][4:2];
    a.push_back('{"x", "y"});
    b = a;
    `checks(b[0][1], "x");
    `checks(b[0][0], "y");
    c[1] = '{1.5, 2.5, 3.5};
    d = c;
    `checkr(d[1][1], 1.5);
    `checkr(d[1][2], 2.5);
    `checkr(d[1][3], 3.5);
    e = new[1];
    e[0] = '{95'h1_00000000_00000001, 95'h2_00000000_00000002, 95'h3};
    f = e;
    `checkh(f[0][4], 95'h1_00000000_00000001);
    `checkh(f[0][3], 95'h2_00000000_00000002);
    `checkh(f[0][2], 95'h3);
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
  end

  // Test: reads of elements, indices and sizes of large input ports
  int ra[int][0:1];
  int rq[$][0:1];
  int index = 0;
  int column = 0;
  bit all = 0;
  int elem;
  int qelem;
  int count;
  longint sum;
  reads u_reads (
      .pa(ra),
      .pq(rq),
      .index(index),
      .column(column),
      .all(all),
      .elem(elem),
      .qelem(qelem),
      .count(count),
      .sum(sum)
  );
  initial begin
    for (int i = 0; i < 20000; ++i) begin
      ra[i] = '{i + 1, i};
      rq.push_back('{i + 3, i + 2});
    end
    for (int i = 0; i < 20000; ++i) begin
      index = i;
      column = i % 2;
      #1;
      `checkd(elem, i + column);
      `checkd(qelem, i + 2 + column);
    end
    `checkd(count, 40000);
    ra[-1] = '{1, 1};
    all = 1;
    #1 `checkd(count, 40001);
    `checkd(sum, 60001);
    `checkd(waits, 2);
    `checkd(changes, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
