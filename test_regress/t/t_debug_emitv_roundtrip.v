// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package p;
  typedef struct {
    logic x;
    logic y;
  } S;
  typedef int pq_t[$];
endpackage

typedef int uq_t[$];

class C;
  typedef int cq_t[$];
endclass

module t;
  // Of the same name as the package's, with the members reversed
  typedef struct {
    logic y;
    logic x;
  } S;
  typedef struct packed {
    logic \a-b ;
    logic \default ;
  } E;
  typedef struct packed {logic [1:0] f;} \s-t ;
  typedef int rv_t[0:1];
  typedef int d_t[];
  typedef int q_t[$];

  p::S ps;
  E e;
  int rb[1:0];
  int ua[0:1];
  int bs;
  int ia[0:1];
  \s-t es;
  int rv[0:1];
  int d[];
  int n;
  int np;
  int nc;
  int nu;
  int q[$];

  initial begin
    rb = '{5, 6};
    // Printed as written before width, and as converted after, then read back (see .py)
    ps = p::S'{x: 1, y: 0};
    e = '{\a-b : 1, \default : 0};
    ua = rb;
    bs = int'(\s-t '{f: 2'b10} == 2'b10);
    ia = '{1: 8, 0: 7};
    es = \s-t '{f: 2'b10};
    rv = rv_t'(rb);
    d = d_t'(rb);
    n = $size(q_t'(rb));
    np = p::pq_t'(rb).size();
    nc = C::cq_t'(rb).size();
    nu = uq_t'(rb).size();
    // Not read back: compiled and run as written
    q = rb;
    wait (q_t'(rb) == q);
    `checkh(ps.x, 1'b1);
    `checkh(ps.y, 1'b0);
    `checkh(e, 2'b10);
    `checkh(ua[0], 5);
    `checkh(ua[1], 6);
    `checkh(bs, 1);
    `checkh(ia[0], 7);
    `checkh(ia[1], 8);
    `checkh(es, 2'b10);
    `checkh(rv[0], 5);
    `checkh(rv[1], 6);
    `checkh(d[0], 5);
    `checkh(d[1], 6);
    `checkh(n, 2);
    `checkh(np, 2);
    `checkh(nc, 2);
    `checkh(nu, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
