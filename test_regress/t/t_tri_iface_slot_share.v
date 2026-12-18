// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets in one module sharing contribution slots, each through a
// path of instances to another interface instance, beside drivers through a port
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  tri1 d;
endinterface

module holder (
    sif p
);
  sif own ();
endmodule

// Also drives the net of its own interface instance through a path of instances
module inner;
  bit en, v;
  sif u ();
  assign u.d = en ? v : 1'bz;
endmodule

module t;
  bit ena, enb, enp, enw, va, vb, vp, vw, enb2, vb2, eno, vo;
  inner in1 ();
  sif a ();
  sif b ();
  holder h (.p(a));
  // Through instances: a and b, and the instance in h
  assign a.d = ena ? va : 1'bz;
  assign b.d = enb ? vb : 1'bz;
  // A second driver through the same path
  assign b.d = enb2 ? vb2 : 1'bz;
  // Another module's instance, which that module drives too
  assign in1.u.d = eno ? vo : 1'bz;
  assign h.own.d = enw ? vw : 1'bz;
  // Through a port, to a again
  assign h.p.d = enp ? vp : 1'bz;
  initial begin
    #1;
    `checkh(a.d, 1'b1);
    `checkh(b.d, 1'b1);
    `checkh(h.own.d, 1'b1);
    ena = 1;
    va = 0;
    enb = 1;
    vb = 1;
    enw = 1;
    vw = 0;
    #1;
    `checkh(a.d, 1'b0);
    `checkh(b.d, 1'b1);
    `checkh(h.own.d, 1'b0);
    ena = 0;
    enp = 1;
    vp = 0;
    enb = 0;
    #1;
    `checkh(a.d, 1'b0);
    `checkh(h.p.d, 1'b0);
    `checkh(b.d, 1'b1);
    enp = 0;
    #1;
    `checkh(a.d, 1'b1);
    // Each of two drivers through one path, alone and together
    enb2 = 1;
    vb2 = 0;
    #1;
    `checkh(b.d, 1'b0);
    enb2 = 0;
    enb = 1;
    vb = 0;
    #1;
    `checkh(b.d, 1'b0);
    enb2 = 1;
    #1;
    `checkh(b.d, 1'b0);
    enb = 0;
    enb2 = 0;
    #1;
    `checkh(b.d, 1'b1);
    // Each of two modules driving one instance's net, alone and together
    `checkh(in1.u.d, 1'b1);
    eno = 1;
    vo = 0;
    #1;
    `checkh(in1.u.d, 1'b0);
    eno = 0;
    in1.en = 1;
    in1.v = 0;
    #1;
    `checkh(in1.u.d, 1'b0);
    eno = 1;
    #1;
    `checkh(in1.u.d, 1'b0);
    in1.en = 0;
    eno = 0;
    #1;
    `checkh(in1.u.d, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
