// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers in one module of interface nets through names that may denote one interface
// instance: two interface ports bound to one instance, a port and an absolute path to it, and
// ports bound the other way round in another instance of the module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface I;
  tri d;
endinterface

module H (
    I a,
    I b,
    input logic ea,
    va,
    eb,
    vb
);
  assign a.d = ea ? va : 1'bz;
  assign b.d = eb ? vb : 1'bz;
endmodule

module X (
    I a,
    input logic ea,
    va,
    eb,
    vb
);
  assign a.d = ea ? va : 1'bz;
  assign t.x.d = eb ? vb : 1'bz;
endmodule

module t;
  // Two ports bound to one instance
  I u ();
  logic ea = 1, va = 1, eb = 0, vb = 0;
  H h (
      u,
      u,
      ea,
      va,
      eb,
      vb
  );
  // A port and an absolute path to one instance
  I x ();
  logic xa = 1, xva = 1, xb = 0, xvb = 0;
  X xd (
      x,
      xa,
      xva,
      xb,
      xvb
  );
  // Ports bound the other way round in another instance
  I u0 ();
  I u1 ();
  logic e1a = 1, v1a = 1, e1b = 0, v1b = 0, e2a = 0, v2a = 0, e2b = 0, v2b = 0;
  H h1 (
      u0,
      u1,
      e1a,
      v1a,
      e1b,
      v1b
  );
  H h2 (
      u1,
      u0,
      e2a,
      v2a,
      e2b,
      v2b
  );
  initial begin
    #1;
    `checkh(u.d, 1'b1);
    `checkh(x.d, 1'b1);
    `checkh(u0.d, 1'b1);
    `checkh(u1.d, 1'bz);
    ea = 0;
    eb = 1;
    xa = 0;
    xb = 1;
    e1a = 0;
    e2b = 1;
    #1;
    `checkh(u.d, 1'b0);
    `checkh(x.d, 1'b0);
    `checkh(u0.d, 1'b0);
    `checkh(u1.d, 1'bz);
    eb = 0;
    xb = 0;
    e2b = 0;
    e1b = 1;
    v1b = 1;
    #1;
    `checkh(u.d, 1'bz);
    `checkh(x.d, 1'bz);
    `checkh(u0.d, 1'bz);
    `checkh(u1.d, 1'b1);
    e1b = 0;
    e2a = 1;
    #1;
    `checkh(u0.d, 1'bz);
    `checkh(u1.d, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
