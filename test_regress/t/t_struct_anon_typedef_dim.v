// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Typedefs of anonymous unpacked structs with an unpacked dimension

typedef struct {
  int a;
} unit_assoc_t[int];

package p;
  typedef struct {
    int a;
  } assoc_t[int];
  typedef struct {
    int a;
  } fixed_t[3:1];
  typedef struct {
    int a;
  } dyn_t[];
  typedef struct {
    int a;
  } queue_t[$];
  typedef union {
    int a;
    bit [31:0] b;
  } union_t[1:3];

  class h_c;
    int v;
  endclass
  typedef enum {
    E0,
    E1,
    E2
  } e_t;
  // Members needing construction, by an enum-keyed dimension
  typedef struct {
    string s;
    int d[];
    h_c h[int];
  } rich_t[e_t];

  class c_c;
    assoc_t m;
    rich_t r;
  endclass

  class o_c;
    typedef struct {
      int a;
    } own_t[int];
    own_t o;
  endclass
endpackage

module t;
  typedef struct {
    int a;
  } mod_assoc_t[int];

  initial begin
    p::c_c c;
    p::h_c h;
    c = new;
    h = new;
    c.m[3].a = 7;
    `checkd(c.m[3].a, 7);
    `checks($sformatf("%p", c.m), "'{'h3:'{a:'h7}}");
    h.v = 9;
    c.r[p::E1].s = "x";
    c.r[p::E1].d = new[3];
    c.r[p::E1].d[2] = 4;
    c.r[p::E1].h[5] = h;
    `checks(c.r[p::E1].s, "x");
    `checkd(c.r[p::E1].d[2], 4);
    `checkd(c.r[p::E1].h[5].v, 9);
    `checkd(c.r.num(), 1);
  end

  initial begin
    p::o_c o;
    o = new;
    o.o[4].a = 12;
    `checkd(o.o[4].a, 12);
  end

  initial begin
    p::fixed_t f;
    p::dyn_t d;
    p::queue_t q;
    f[3].a = 5;
    d = new[2];
    d[1].a = 6;
    q.push_back('{a: 8});
    `checkd(f[3].a, 5);
    `checkd(d[1].a, 6);
    `checkd(q[0].a, 8);
  end

  initial begin
    p::union_t u;
    u[2].a = 13;
    `checkd(u[2].a, 13);
  end

  initial begin
    unit_assoc_t u;
    mod_assoc_t m;
    u[1].a = 10;
    m[-1].a = 11;
    `checkd(u[1].a, 10);
    `checkd(m[-1].a, 11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
