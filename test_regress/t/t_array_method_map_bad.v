// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class A;
endclass

class B extends A;
endclass

module sub (
    input int q[$]
);
endmodule

module sub2 (
    input int q[2]
);
endmodule

module sub7 (
    input bit [6:0] q[$]
);
endmodule

module subo (
    output int q[$]
);
endmodule

module subf (
    input int q[2]
);
endmodule

module subi (
    inout int q[2]
);
endmodule

module subr (
    ref int q[2]
);
endmodule

module t;
  typedef enum bit [6:0] {
    E0 = 0,
    E1 = 1
  } e_t;
  typedef struct {int x;} s1_t;
  typedef int w_t[*];
  typedef struct {int x;} s2_t;
  typedef struct {int q[$];} qs_t;
  typedef int ti_t[int];

  int a[int];
  int w[*];
  int s[string];
  int u[int unsigned];
  int ca[A];
  int cb[B];
  int qi[$];
  int d[];
  int f[2];
  bit [7:0] q8[$];
  bit [6:0] q7[$];
  bit [6:0] d7[];
  int af3[int][3];
  int sa[string];
  int si;
  int ar2[int][2];
  bit [6:0] a7[int];
  e_t e7[int];
  e_t eq[int][$];
  bit [6:0] bq[int][$];
  int iq[int][$];
  int id[int][];
  s1_t s1[int];
  s2_t s2[int];
  w_t wq[$];
  real r[int];
  logic [7:0] l8[int];
  bit [7:0] b8[int];
  A aa[int];
  B ba[int];
  chandle ch[int];
  qs_t qs;
  int qq[$][$];
  int sq[$][string];
  int qqa[$][$];
  ti_t tq[$];
  logic [7:0] lq8[$];
  bit sel;
  bit [63:0] x64;
  bit cmp;
  int qw[$];
  int dw[];
  string sa3[int];
  string sf3[3];
  typedef enum {M0, M1} me_t;
  me_t cmp_e[int];
  byte cmp_b[A];
  real cmp_r[B];
  int q1[1];
  A cq[$][$];
  A cd[];
  int fq2[2][3];
  int ap3[int][3];
  string sqs[$];
  string ssa[int];

  function automatic void f_int(int q[$]);
  endfunction

  function automatic void f_bit7(bit [6:0] q[$]);
  endfunction

  task automatic t_out(output int q[$]);
  endtask
  task automatic t_out_int(output int q);
    q = 0;
  endtask

  task automatic t_inout(inout int q[$]);
  endtask

  task automatic t_ref(ref int q[$]);
  endtask

  task automatic t_out_assoc(output int q[int]);
  endtask

  // A default argument is copied to the argument as an input (IEEE 1800-2023 13.5.3)
  function automatic int f_def_kind(int q[$] = a.map with (item));
    return q.size();
  endfunction

  function automatic int f_def_width(bit [6:0] q[$] = q8.map with (item));
    return q.size();
  endfunction

  task automatic t_inout_assoc(inout int q[int]);
  endtask

  sub u_sub (.q(a.map with (item)));
  sub2 u_sub2 (.q(a.map with (item)));
  sub7 u_sub7 (.q(q8.map with (item)));
  subo u_subo (.q(a.map with (item)));
  subi u_subi (.q(a.map with (item)));
  subf u_subf (.q(a.map with (item)));
  subr u_subr (.q(a.map with (item)));

  // A map result keeps the index type and keys (IEEE 1800-2023 7.12.5)
  // and has elements of the type of its with expression
  initial begin
    qi = a.map with (item);
    qi = w.map with (item);
    d = a.map with (item);
    f = a.map with (item);
    d = sel ? (a.map with (item + 10)) : (a.map with (item));
    s = a.map with (item);
    s = w.map with (item);
    u = a.map with (item);
    cb = ca.map with (item);
    s = sel ? (a.map with (item)) : (a.map with (item));
    q7 = q7.map with (item + 1);
    q7 = q8.map with (item);
    d7 = q8.map with (item);
    ar2 = af3.map with (item);
    q7 = sel ? (q8.map with (item)) : (q8.map with (item));
    q7 = sel ? (q7.map with (item)) : (q8.map with (item));
    e7 = a7.map with (item);
    eq = bq.map with (item);
    id = iq.map with (item);
    s2 = s1.map with (item);
    qi = wq.map with (item);
    wq = qi.map with (item);
    ch = r.map with (item);
    b8 = l8.map with (item);
    aa = ba.map with (item);
    f_int(a.map with (item));
    f_bit7(q8.map with (item));
    t_out(a.map with (item));
    t_out(sel ? (a.map with (item)) : (s.map with (item)));
    {>>{x64}} = (sel ? (a.map with (item)) : (s.map with (item)));
    cmp = (a.map with (item)) == a;
    qw = {0, (sel ? (w.map with (item)) : dw)};
    qw = {(sel ? (w.map with (item)) : (a.map with (item)))};
    sf3 = {"zz", sa3.map with (item), "ax"};
    cmp = (cmp_e.map with (item)) == a;
    cmp = (cmp_b.map with (item + 0.5)) == cmp_r;
    q1 = {(sel ? (w.map with (item)) : (w.map with (item)))};
    fq2 = {ap3.map with (item)};
    fq2 = {ap3.map with (item), '{1, 2, 3}};
    sqs = {ssa};
    t_out_int(sel ? (a.map with (item)) : (a.map with (item)));
    t_inout(a.map with (item));
    t_ref(a.map with (item));
    t_out_assoc(a.map with (item));
    t_inout_assoc(a.map with (item));
    void'(f_def_kind());
    void'(f_def_width());
    q7 = sel ? (lq8.map with (item)) : (q7.map with (item));
    si = a.map with (item);
    // Spliced (IEEE 1800-2023 10.10), chosen with an array that is not castable to it
    qi = {0, (sel ? a.map with (item) : sa)};
    // Assigned to a member or element (IEEE 1800-2023 7.5.1, 7.10.2, 10.9)
    d = new[2] (a.map with (item));
    qs = '{q: a.map with (item)};
    qq = '{a.map with (item)};
    qq = '{2{a.map with (item)}};
    qq.push_back(a.map with (item));
    qq.push_front(a.map with (item));
    qq.insert(1, a.map with (item));
    sq.push_back(a.map with (item));
    cq.push_back(ba.map with (item));
    cq.insert(0, ba.map with (item));
    cd = new[1] (ba.map with (item));
    qqa = {a};
    qi = {0, a};
    qi = a.map with (item).sort();
    tq = '{(w.map with (item))};
  end
endmodule
