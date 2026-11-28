// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A nonexistent element of an associative array with 4-state elements reads X, the default of
// its type, unless another default is given (IEEE 1800-2023 7.8.6): all ones with --x-assign 1,
// else 0, random with unique. A 2-state element reads 0. In an unpacked struct element, each
// member reads its own type's default or its initializer (Table 7-1).
class C;
  logic [7:0] m[int];
  logic [7:0] mm[int][int];
endclass

module t;
  typedef logic [7:0] byte4_t;
  typedef logic [14:0] l15_t;
  typedef struct packed {
    logic [3:0] hi;
    logic [3:0] lo;
  } ps_t;
  typedef enum logic [1:0] {
    E0,
    E1
  } e4_t;
`ifdef X_ONE
  localparam logic XB = 1'b1;
`else
  localparam logic XB = 1'b0;
`endif
  logic [7:0] la[int];
  logic [7:0] after_la;
  bit [7:0] ba[int];
  logic [69:0] lw[string];
  logic [39:0] lq[*];
  logic [7:0] ld[int] = '{default: 8'h5a};
  logic [7:0] le[int];
  logic [7:0] ln[int][string];
  byte4_t ta[int];
  ps_t pa[int];
  e4_t ea[int];
  l15_t a15[int];
  l15_t w15[*];
  C c;

  function automatic logic [7:0] f(int k);
    logic [7:0] fa[int];
    return fa[k];
  endfunction

  // Members whose initializer gives an associative array keep the type default
  typedef logic [7:0] lassoc_t[int];
  typedef struct {lassoc_t values;} inner_t;
  typedef struct {
    inner_t payload = '{values: '{3: 8'h44}};
    lassoc_t given = '{3: 8'h55, default: 8'h66};
  } outer_t;
  outer_t so;

  typedef struct {
    logic [6:0] v;
    bit [3:0] two;
    bit [5:0] tag = 53;
    logic [2:0] init4 = 3'b101;
    integer i;
    logic [62:0] wide;
    logic [69:0] w70;
  } mixed_t;
  typedef struct {
    mixed_t inner;
    logic [4:0] l;
    logic [6:0] arr[2];
  } nested_t;
  typedef struct {bit [3:0] b;} two_only_t;
  typedef struct {
    bit [3:0] b;
    logic [6:0] x;
  } late_t;
  mixed_t ma[int];
  mixed_t mw[*];
  nested_t na[int];
  two_only_t ta2[int];
  late_t lt[int];
  typedef struct {
    bit [3:0] b;
    logic [6:0] arr[2];
  } arr_only_t;
  arr_only_t ao[int];
  // An unpacked union has the value of its first member
  typedef union {
    bit [32:0] b;
    logic [32:0] x;
  } two_first_t;
  typedef union {
    logic [32:0] x;
    bit [32:0] b;
  } four_first_t;
  two_first_t ua[int];
  four_first_t uf[int];
  // The elements a dynamic array or queue in an entry creates have their initial value
  typedef logic [32:0] dyn33_t[];
  typedef logic [32:0] q33_t[$];
  typedef struct {
    logic [32:0] sibling;
    dyn33_t d;
    q33_t q;
  } holder_t;
  holder_t ha[int];
  typedef struct {
    q33_t q;
    bit b;
  } bit_holder_t;
  bit_holder_t hb[int];
  typedef struct {
    q33_t q;
    logic [6:0] after_q;
  } q_first_t;
  typedef struct {
    dyn33_t d;
    logic [6:0] after_d;
  } d_first_t;
  q_first_t qf[int];
  d_first_t df[int];
  typedef struct {
    real r;
    string s;
    C h;
    logic [3:0] x;
  } other_t;
  other_t oa[int];
  logic [6:0] fx[int][2];
  // An automatic variable's default is not random
  function automatic logic [62:0] f63(int k);
    logic [62:0] fa[int];
    return fa[k];
  endfunction
  int k3 = 3;
  q33_t sq;
`ifdef X_UNIQUE
  initial begin
    // Only the 4-state members are random; the others read 0 or their initializer
    `checkh(ma[9].two, 4'h0);
    `checkh(ma[9].tag, 6'd53);
    `checkh(ma[9].init4, 3'b101);
    `checkh(ma[9].wide != 63'h0, 1'b1);
    `checkh(ma[9].w70 != 70'h0, 1'b1);
    `checkh(f63(3), 63'h0);
    `checkh(na[9].inner.two, 4'h0);
    `checkh(na[9].inner.wide != 63'h0, 1'b1);
    `checkh(ta2[9].b, 4'h0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`else
  initial begin
    la[1] = 8'h11;
    ba[1] = 8'h22;
    le = '{default: 8'h33};
    c = new;
    `checkh(ma[9].v, {7{XB}});
    `checkh(ma[9].two, 4'h0);
    `checkh(ma[9].tag, 6'd53);
    `checkh(ma[9].init4, 3'b101);
    `checkh(ma[9].i, {32{XB}});
    `checkh(ma[9].wide, {63{XB}});
    `checkh(ma[9].w70, {70{XB}});
    `checkh(f63(3), {63{XB}});
    `checkh(after_la, 8'h00);
    `checkh(fx[9][1], {7{XB}});
    `checkh(oa[9].r == 0.0, 1'b1);
    `checkh(oa[9].s == "", 1'b1);
    `checkh(oa[9].h == null, 1'b1);
    `checkh(oa[9].x, {4{XB}});
    `checkh(mw["k"].v, {7{XB}});
    `checkh(mw["k"].two, 4'h0);
    `checkh(na[9].inner.v, {7{XB}});
    `checkh(na[9].inner.two, 4'h0);
    `checkh(na[9].inner.tag, 6'd53);
    `checkh(na[9].l, {5{XB}});
    `checkh(na[9].arr[1], {7{XB}});
    `checkh(ta2[9].b, 4'h0);
    `checkh(lt[9].b, 4'h0);
    `checkh(lt[9].x, {7{XB}});
    `checkh(ao[9].b, 4'h0);
    `checkh(ao[9].arr[0], {7{XB}});
    `checkh(ua[9].b, 33'h0);
    `checkh(uf[9].x, {33{XB}});
    `checkh(ha[9].sibling, {33{XB}});
    ha[1].d = new[1];
    `checkh(ha[1].d[0], 33'h0);
    ha[1].d = new[3] (ha[1].d);
    `checkh(ha[1].d[2], 33'h0);
    ha[1].q.push_back(33'h5);
    `checkh(ha[1].q[0], 33'h5);
    sq.push_back(33'h5);
    `checkh(ha[1].q[k3], sq[k3]);
    `checkh(ha[9].q[k3], sq[k3]);
    `checkh(hb[9].q[k3], sq[k3]);
    `checkh(qf[9].after_q, {7{XB}});
    `checkh(df[9].after_d, {7{XB}});
    `checkh(ha[1].sibling, {33{XB}});
    ma[1].v = 7'h11;
    `checkh(ma[1].two, 4'h0);
    `checkh(ma[1].i, {32{XB}});
    `checkh(la[7], {8{XB}});
    `checkh(la[1], 8'h11);
    `checkh(ba[7], 8'h00);
    `checkh(lw["zz"], {70{XB}});
    `checkh(lq[9], {40{XB}});
    `checkh(ld[3], 8'h5a);
    `checkh(le[3], 8'h33);
    `checkh(ln[1]["x"], {8{XB}});
    `checkh(c.m[4], {8{XB}});
    `checkh(c.mm[1][2], {8{XB}});
    `checkh(f(3), {8{XB}});
    `checkh(ta[2], {8{XB}});
    `checkh(pa[2], {8{XB}});
    `checkh(ea[2], {2{XB}});
    `checkh(a15[2], {15{XB}});
    `checkh(w15[2], {15{XB}});
    `checkh(so.payload.values[3], 8'h44);
    `checkh(so.payload.values[9], {8{XB}});
    `checkh(so.given[9], 8'h66);
    so.given = '{4: 8'h77};
    `checkh(so.given[9], {8{XB}});
    la.delete();
    `checkh(la[1], {8{XB}});
    `checkh(la.num(), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`endif
endmodule
