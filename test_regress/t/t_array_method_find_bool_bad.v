// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The 'with' expression of a find method shall be a Boolean value (IEEE 1800-2023 7.12.1)

interface ifc;
endinterface

class Cls;
  function void f();
  endfunction
endclass

module t;
  ifc i ();

  typedef string str_t;
  typedef Cls cls_t;
  typedef struct {int a;} us_t;
  typedef union {
    int a;
    int b;
  } uu_t;

  // Not a Boolean value
  initial begin
    int q[$];
    int r[$];
    string s;
    str_t ts;
    us_t st;
    r = q.find() with (s);
    r = q.find_first() with (ts);
    r = q.find_last() with ({s, "x"});
    r = q.find_index() with (s.toupper());
    r = q.find_first_index() with (st);
    r = q.find_last_index() with (st.a == 0 ? s : s);
  end

  initial begin
    int d[];
    int f[3];
    int r[$];
    uu_t un;
    int fa[2];
    int da[];
    int qa[$];
    int aa[int];
    int wa[*];
    virtual ifc vi;
    r = d.find() with (un);
    r = d.find_index() with (fa);
    r = f.find_first() with (da);
    r = f.find_last_index() with (qa);
    r = f.find_last() with (aa);
    r = f.find_first_index() with (wa);
    vi = i;
    r = d.find_last() with (vi);
  end

  initial begin
    int ai[int];
    int as[string];
    int aw[*];
    string sq[$];
    int r[$];
    string rs[$];
    r = ai.find() with (sq[0]);
    r = ai.find_index() with (sq);
    r = as.find() with (item.index);
    rs = as.find_first_index() with (item.index);
    r = aw.find() with (sq[0].substr(0, 0));
    r = aw.find_last() with (sq);
    rs = sq.find() with (item);
    r = sq.find_index() with (item);
  end

  initial begin
    int q[$];
    int p[$];
    int r[$];
    r = q.find() with (p.delete());
  end

  // An error in the expression is reported once
  function automatic void vf();
  endfunction
  initial begin
    int q[$];
    int r[$];
    string s;
    int fa[2];
    int fb[3];
    r = q.find() with (vf());
    r = q.find_index() with (s + 1);
    r = q.find_first() with ({s + 1, "x"});
    r = q.find_last() with (q.size() > 0 ? s + 1 : s);
    r = q.find_first_index() with (q.size() > 0 ? fa : fb);
  end
  initial begin
    int q[$];
    int r[$];
    int n;
    Cls c;
    r = q.find() with (c.f());
    r = q.find_index() with (n.nosuch());
    r = q.find_last() with (type (int'(n.nosuch()))'(1));
  end
  initial begin
    int q[$];
    int r[$];
    string sw[*];
    string sa[int];
    string sd[];
    string sq[$];
    string su[2];
    r = q.find() with (sw.nosuch());
    r = q.find() with (sa.nosuch());
    r = q.find() with (sd.nosuch());
    r = q.find() with (sq.nosuch());
    r = q.find() with (su.nosuch());
  end
  for (genvar i = 1; i <= 2; ++i) begin : g
    int q[$];
    int r[$];
    string s;
    initial r = q.find_last_index() with (s + i);
  end
  sub #(1) u1 ();
  sub #(2) u2 ();

  // An error in a nested 'with' expression does not hide the error
  initial begin
    int q[$];
    int r[$];
    string s;
    r = q.find(x) with (q.find(y) with (s));
    r = q.find_index(x) with (q.find_index(y) with (s + 1));
  end

  // A nested 'with' of another method keeps its diagnostics
  initial begin
    int q[$];
    int r[$];
    int fa[2];
    int x;
    bit b;
    r = q.find() with (q.sum() with (b ? fa : {x, x}) > 0);
  end

  // A warning reported as an error does not hide the error
  initial begin
    int q[$];
    int r[$];
    string s;
    r = q.find() with (item ? s : s);
  end

  // An error in the body of a function called in the expression does not hide the error
  function automatic string fs(int x);
    int a[2];
    int y;
    y = a;
    return "";
  endfunction
  initial begin
    int q[$];
    int r[$];
    r = q.find_last() with (fs(item));
  end

  // The diagnostics in the body of a function declared after its use in the expression are kept
  initial begin
    int q[$];
    int r[$];
    r = q.find_first() with (fw(item));
  end
  function automatic bit fw(int x);
    int a[2];
    int t3[3];
    bit b;
    t3 = {b ? a : {x, x}, x, x};
    return 1'b1;
  endfunction

  // The diagnostics of a class property declared after its use in the expression are kept
  class Cd;
    bit b;
    int a[2];
    int x;
    function void run();
      int q[$];
      int r[$];
      r = q.find() with (later[0] != 0);
    endfunction
    type (b ? a : {x, x}) later;
  endclass

  // Boolean values
  initial begin
    int q[$];
    int ai[int];
    int aw[*];
    int r[$];
    real re;
    chandle ch;
    Cls c;
    cls_t tc;
    string s;
    r = q.find() with (null);
    r = q.find_index() with (null);
    r = ai.find() with (null);
    r = aw.find() with (null);
    r = q.find() with (re);
    r = q.find_first() with (ch);
    r = q.find_last() with (c);
    r = ai.find_last_index() with (tc);
    r = q.find_index() with (s == "x");
    r = ai.find_index() with ("x");
    r = aw.find() with (s.len());
  end
endmodule

module sub #(
    parameter int P = 1
);
  int q[$];
  int r[$];
  string s;
  initial r = q.find() with (s - P);
endmodule
