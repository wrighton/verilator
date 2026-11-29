// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  typedef struct {
    real x;
    int i;
  } rs_t;
  rs_t s;
endinterface

module t;
  localparam real NAN = $bitstoreal(64'h7ff8_0000_0000_0000);

  // Changes of unpacked aggregates holding reals, each counted once (IEEE 1800-2023 9.4.2), so
  // a NaN that keeps its bits is no change, and a change of the sign of zero is one
  typedef struct {
    real x;
    int i;
  } rs_t;
  typedef struct {
    real r[2];
    logic [6:0] b;
  } ra_t;

  // Members that are containers of reals
  typedef struct {
    real q[$];
    int i;
  } rq_t;
  typedef struct {
    real d[];
  } rd_t;
  typedef struct {
    real w[int];
    rs_t e[$];
  } rw_t;

  real ra[2];
  rs_t rs;
  rq_t cq;
  rd_t cd;
  rw_t cw;
  int nq = 0;
  int nd = 0;
  int nw = 0;
  ra_t rr;
  rs_t ar[2];
  int na = 0;
  int ns = 0;
  int nr = 0;
  int nar = 0;
  int nv = 0;
  real ca[2];
  ifc vi ();
  virtual ifc vif = vi;

  always @(ra) ++na;
  always @(rs) ++ns;
  always @(rr) ++nr;
  always @(ar) ++nar;
  always @(vif.s) ++nv;
  always_comb ca = ra;
  always @(cq) ++nq;
  always @(cd) ++nd;
  always @(cw) ++nw;

  task automatic setc(real x);
    cq.q[0] = x;
    cd.d[1] = x;
    cw.w[5] = x;
    cw.e[0].x = x;
  endtask

  task automatic checkc(int exp, int expw);
    #1;
    `checkd(nq, exp);
    `checkd(nd, exp);
    `checkd(nw, expw);
    nq = 0;
    nd = 0;
    nw = 0;
  endtask

  task automatic check(int expa, int exps);
    #1;
    `checkd(na, expa);
    `checkd(ns, exps);
    `checkd(nr, exps);
    `checkd(nar, exps);
    `checkd(nv, exps);
    na = 0;
    ns = 0;
    nr = 0;
    nar = 0;
    nv = 0;
  endtask

  task automatic setall(real a0, real a1, real x, int i);
    ra[0] = a0;
    ra[1] = a1;
    rs.x = x;
    rs.i = i;
    rr.r[1] = x;
    rr.b = 7'(i);
    ar[1].x = x;
    ar[1].i = i;
    vi.s.x = x;
    vi.s.i = i;
  endtask

  initial begin
    setall(1.0, 2.0, 1.0, 1);
    #1;
    na = 0;
    ns = 0;
    nr = 0;
    nar = 0;
    nv = 0;
    // A change of value
    setall(1.0, 3.0, 3.0, 1);
    check(1, 1);
    // Zero, then zero with the other sign
    setall(0.0, 3.0, 0.0, 1);
    check(1, 1);
    setall(-0.0, 3.0, -0.0, 1);
    check(1, 1);
    // A NaN, then the same NaN again, then a change of another member
    setall(-0.0, NAN, NAN, 1);
    check(1, 1);
    `checkd(ca[1] != ca[1], 1'b1);
    setall(-0.0, NAN, NAN, 1);
    check(0, 0);
    setall(5.0, NAN, NAN, 2);
    check(1, 1);
    `checkd(ca[0] == 5.0, 1'b1);
    // Containers of reals in structures: a change of value, of the sign of zero, a NaN, then
    // the same NaN, then a change of size
    cq.q = '{1.0};
    cd.d = new[2];
    cw.e = '{'{1.0, 1}};
    setc(1.0);
    #1;
    nq = 0;
    nd = 0;
    nw = 0;
    setc(2.0);
    checkc(1, 1);
    setc(0.0);
    checkc(1, 1);
    setc(-0.0);
    checkc(1, 1);
    setc(NAN);
    checkc(1, 1);
    setc(NAN);
    checkc(0, 0);
    cq.q.push_back(NAN);
    cd.d = new[3](cd.d);
    cw.w[6] = NAN;
    checkc(1, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
