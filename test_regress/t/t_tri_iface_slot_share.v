// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets in one module sharing contribution slots, each through a
// path of instances to another interface instance, beside drivers through a port
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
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

module t;
  bit ena, enb, enp, enw, va, vb, vp, vw;
  sif a ();
  sif b ();
  holder h (.p(a));
  // Through instances: a and b, and the instance in h
  assign a.d = ena ? va : 1'bz;
  assign b.d = enb ? vb : 1'bz;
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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
