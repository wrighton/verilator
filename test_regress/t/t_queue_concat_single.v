// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Unpacked array concatenations of strings, and of a single item

package p;
  typedef string str_q[$];
  str_q causes = {"a", "b"};
  str_q status = {"c"};
endpackage

class Cls;
  int x;
endclass

class ClsD extends Cls;
endclass

class Der extends Cls;
endclass

module t;
  typedef string str_q[$];
  typedef struct {int a; int b;} s_t;
  typedef struct packed {logic [7:0] a; logic [7:0] b;} ps_t;
  typedef enum {A, B, C} e_t;
  typedef int iq_t[$];
  typedef e_t eq_t[$];
  typedef logic [1:0][7:0] pa_t;
  typedef Cls cq_t[$];
  typedef Cls cls_q[$];
  typedef Cls cls_d[];
  s_t sq[$];
  s_t sd[];
  ps_t pq[$];
  e_t eq[$];
  logic [1:0][7:0] paq[$];
  shortint shq[$];
  byte by1;
  byte by2;
  string s[$];
  string r[$];
  string d[];
  string e[];
  string u[2];
  string u2[2];
  string b[$:3];
  string one;
  int iq[$];
  int ir[$];
  int iqq[$][$];
  int iu[2];
  int iu2[2];
  int id[];
  Cls cq[$];
  Cls cr[$];
  bit pick;
  int calls;
  int nrep;
  Cls cd[];
  cls_q cqq[$];
  cls_q cqd[];
  cls_q cqb[$:3];
  cls_d cdq[$];
  Der dq[$];

  function automatic str_q get(int sel);
    str_q result;
    if (sel == 0) result = {p::causes, p::status, "d"};
    else result = {p::causes};
    return result;
  endfunction
  function automatic str_q ret(str_q q);
    return {q};
  endfunction
  function automatic int cnt(str_q q);
    return q.size();
  endfunction
  function automatic string counted(string x);
    ++calls;
    return x;
  endfunction
  function automatic cls_q handles(Cls c);
    return {c, c};
  endfunction

  initial begin
    Cls c;
    Der dh;
    `checkp(get(0), "'{\"a\", \"b\", \"c\", \"d\"}");
    `checkp(get(1), "'{\"a\", \"b\"}");
    one = "z";
    s = {"x", one, "y"};
    r = {s};
    `checkp(r, "'{\"x\", \"z\", \"y\"}");
    r = {"w"};
    `checkp(r, "'{\"w\"}");
    r = {one};
    `checkp(r, "'{\"z\"}");
    d = {s};
    `checkp(d, "'{\"x\", \"z\", \"y\"}");
    e = {d};
    `checkp(e, "'{\"x\", \"z\", \"y\"}");
    u = '{"m", "n"};
    r = {u};
    `checkp(r, "'{\"m\", \"n\"}");
    u2 = {u};
    `checkp(u2[0], "\"m\"");
    `checkp(u2[1], "\"n\"");
    b = {s};
    `checkp(b, "'{\"x\", \"z\", \"y\"}");
    r = {b};
    `checkp(r, "'{\"x\", \"z\", \"y\"}");
    `checkp(ret(s), "'{\"x\", \"z\", \"y\"}");
    `checkd(cnt({s}), 3);
    `checkd(cnt({p::status}), 1);
    r = {p::causes, s, "q"};
    `checkp(r, "'{\"a\", \"b\", \"x\", \"z\", \"y\", \"q\"}");

    iq = {1, 2};
    ir = {iq};
    `checkp(ir, "'{'h1, 'h2}");
    iqq = {iq};
    `checkp(iqq, "'{'{'h1, 'h2}}");
    iu = '{3, 4};
    iu2 = {iu};
    `checkp(iu2, "'{'h3, 'h4}");
    id = {iu};
    `checkp(id, "'{'h3, 'h4}");

    // Nested concatenations are elements (IEEE 1800-2023 10.10.3)
    r = {{"a", one}};
    `checkp(r, "'{\"az\"}");
    r = {"x", {"a", one}, {2{one}}};
    `checkp(r, "'{\"x\", \"az\", \"zz\"}");
    by1 = 1;
    by2 = 2;
    shq = {{by1, by2}};
    `checkp(shq, "'{'h102}");
    shq = {3, {by1, by2}};
    `checkp(shq, "'{'h3, 'h102}");
    shq = {4, {2{by1}}};
    `checkp(shq, "'{'h4, 'h101}");

    // Typed assignment pattern items, an element or an array of elements by their type
    sq = {s_t'{1, 2}};
    `checkd(sq.size(), 1);
    `checkd(sq[0].a, 1);
    `checkd(sq[0].b, 2);
    sq = {s_t'{3, 4}, s_t'{5, 6}, sq};
    `checkd(sq.size(), 3);
    `checkd(sq[0].a, 3);
    `checkd(sq[1].b, 6);
    `checkd(sq[2].a, 1);
    sd = {s_t'{7, 8}};
    `checkd(sd.size(), 1);
    `checkd(sd[0].a, 7);
    `checkd(sd[0].b, 8);
    pq = {ps_t'{8'h1, 8'h2}};
    `checkd(pq.size(), 1);
    `checkd(pq[0], 16'h102);
    pq = {ps_t'{8'h3, 8'h4}, ps_t'{8'h5, 8'h6}};
    `checkd(pq.size(), 2);
    `checkd(pq[0], 16'h304);
    `checkd(pq[1], 16'h506);
    ir = {iq_t'{1, 2}, 3};
    `checkd(ir.size(), 3);
    `checkd(ir[0], 1);
    `checkd(ir[1], 2);
    `checkd(ir[2], 3);
    ir = {iq_t'{4, 5}};
    `checkd(ir.size(), 2);
    `checkd(ir[0], 4);
    `checkd(ir[1], 5);
    iqq = {iq_t'{6, 7}};
    `checkd(iqq.size(), 1);
    `checkd(iqq[0].size(), 2);
    `checkd(iqq[0][0], 6);
    `checkd(iqq[0][1], 7);
    eq = {eq_t'{A, C}};
    `checkd(eq.size(), 2);
    `checkd(eq[0], A);
    `checkd(eq[1], C);
    paq = {pa_t'{8'h1, 8'h2}};
    `checkd(paq.size(), 1);
    `checkd(paq[0], 16'h102);

    // A conditional item is typed by its operands, so braces there are a concatenation
    for (int k = 0; k < 2; ++k) begin
      pick = k[0];
      r = {pick ? {"a", one} : {one, "a"}};
      `checkd(r.size(), 1);
      `checks(r[0], pick ? "az" : "za");
      r = {pick ? {"a", one} : {one, "a"}, "c"};
      `checkd(r.size(), 2);
      `checks(r[0], pick ? "az" : "za");
      `checks(r[1], "c");
      by1 = 8'h0a;
      by2 = 8'h0b;
      shq = {pick ? {by1, by2} : {by2, by1}};
      `checkd(shq.size(), 1);
      `checkd(shq[0], pick ? 16'h0a0b : 16'h0b0a);
      shq = {pick ? {by1, by2} : {by2, by1}, 16'h0c};
      `checkd(shq.size(), 2);
      `checkd(shq[0], pick ? 16'h0a0b : 16'h0b0a);
      `checkd(shq[1], 16'h000c);
      shq = {pick ? {by1, by2} : 16'h0c0d, 16'h0e};
      `checkd(shq.size(), 2);
      `checkd(shq[0], pick ? 16'h0a0b : 16'h0c0d);
      `checkd(shq[1], 16'h000e);
    end
    pick = 1'b0;
    // A conditional of arrays is an array, spliced
    for (int k = 0; k < 2; ++k) begin
      pick = k[0];
      ir = {pick ? iq_t'{1, 2} : iq_t'{3, 4}};
      `checkd(ir.size(), 2);
      `checkd(ir[0], pick ? 1 : 3);
      `checkd(ir[1], pick ? 2 : 4);
    end
    pick = 1'b0;
    for (int k = 0; k < 2; ++k) begin
      pick = k[0];
      iq = '{1, 2};
      ir = '{3};
      ir = {pick ? iq : ir, 4};
      `checkd(ir.size(), pick ? 3 : 2);
      `checkd(ir[0], pick ? 1 : 3);
      `checkd(ir[ir.size() - 1], 4);
    end
    pick = 1'b0;

    // A string may be replicated no times, giving the empty string, or a number of times that
    // is not constant (IEEE 1800-2023 11.4.12.2)
    r = {{0{one}}};
    `checkd(r.size(), 1);
    `checks(r[0], "");
    d = {{0{one}}};
    `checkd(d.size(), 1);
    `checks(d[0], "");
    calls = 0;
    r = {{0{counted(one)}}};
    `checkd(r.size(), 1);
    `checks(r[0], "");
    `checkd(calls, 1);
    nrep = 3;
    r = {{nrep{one}}, "x"};
    `checkd(r.size(), 2);
    `checks(r[0], "zzz");
    `checks(r[1], "x");
    // Also string literals, for string elements
    r = {{0{"x"}}, "y"};
    `checkd(r.size(), 2);
    `checks(r[0], "");
    `checks(r[1], "y");
    d = {{0{"x"}}, "y"};
    `checkd(d.size(), 2);
    `checks(d[0], "");
    r = {{2{"x"}}, "y"};
    `checks(r[0], "xx");
    `checks(r[1], "y");
    d = {{2{"x"}}, "y"};
    `checks(d[0], "xx");
    r = {{nrep{"x"}}, "y"};
    `checks(r[0], "xxx");
    d = {{nrep{"x"}}, "y"};
    `checks(d[0], "xxx");
    `checks(d[1], "y");
    // Also of nested braces
    r = {{0{{one, one}}}, "y"};
    `checkd(r.size(), 2);
    `checks(r[0], "");
    r = {{0{{"a", "b"}}}, "y"};
    `checkd(r.size(), 2);
    `checks(r[0], "");
    `checks(r[1], "y");

    c = new;
    c.x = 5;
    cq.push_back(c);
    cr = {cq};
    `checkd(cr.size(), 1);
    `checkd(cr[0].x, 5);
    cr = {cq_t'{c, null}, c};
    `checkd(cr.size(), 3);
    if (cr[1] != null || cr[2] != c) `stop;
    cr = {null};
    `checkd(cr.size(), 1);
    if (cr[0] != null) `stop;
    // An array of handles is one element of a queue of such arrays
    cq.push_back(null);
    cqq = {cq};
    `checkd(cqq.size(), 1);
    `checkd(cqq[0].size(), 2);
    if (cqq[0][0] != c || cqq[0][1] != null) `stop;
    cqq = '{cq};
    `checkd(cqq.size(), 1);
    `checkd(cqq[0].size(), 2);
    cqd = {cq};
    `checkd(cqd.size(), 1);
    `checkd(cqd[0].size(), 2);
    if (cqd[0][0] != c || cqd[0][1] != null) `stop;
    cqb = {cq};
    `checkd(cqb.size(), 1);
    `checkd(cqb[0].size(), 2);
    if (cqb[0][0] != c || cqb[0][1] != null) `stop;
    cd = new[2];
    cd[0] = c;
    cdq = {cd};
    `checkd(cdq.size(), 1);
    `checkd(cdq[0].size(), 2);
    if (cdq[0][0] != c || cdq[0][1] != null) `stop;
    cqq = {handles(c)};
    `checkd(cqq.size(), 1);
    `checkd(cqq[0].size(), 2);
    cqq = {cq.find(h) with (h == h)};
    `checkd(cqq.size(), 1);
    `checkd(cqq[0].size(), 2);
    // A queue of handles of a derived class still converts to one of its base class
    dh = new;
    dq.push_back(dh);
    cq = {dq};
    `checkd(cq.size(), 1);
    if (cq[0] != dq[0]) `stop;

    begin
      // An array of a derived class as an item for elements of its base class
      ClsD dh;
      ClsD dq[$];
      ClsD df[1];
      Cls bd[];
      dh = new;
      dh.x = 6;
      dq.push_back(dh);
      df[0] = dh;
      cr = {dq, df};
      `checkd(cr.size(), 2);
      `checkd(cr[1].x, 6);
      bd = {df, dq};
      `checkd(bd.size(), 2);
      `checkd(bd[0].x, 6);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
