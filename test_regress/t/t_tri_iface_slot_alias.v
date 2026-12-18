// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers in one module of interface nets through names that may denote one interface
// instance: two interface ports bound to one instance, a port and an absolute path to it, and
// ports bound the other way round in another instance of the module. A guard: these keep their
// own contribution slots, as before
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

// Drivers through a local instance and the same instance by a path from the top, naming it from
// the module's one instance
module Y (
    input logic ea,
    va,
    eb,
    vb
);
  I u ();
  assign u.d = ea ? va : 1'bz;
  assign t.yi.u.d = eb ? vb : 1'bz;
endmodule

// Drivers through instances in generate blocks, other instances, which share a slot
module G (
    input logic ea,
    va,
    eb,
    vb
);
  if (1) begin : g1
    I u ();
  end
  for (genvar k = 0; k < 1; ++k) begin : g2
    I u ();
  end
  assign g1.u.d = ea ? va : 1'bz;
  assign g2[0].u.d = eb ? vb : 1'bz;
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
  // A local instance and the same instance through the top
  logic ya = 1, yva = 1, yb = 0, yvb = 0;
  Y yi (
      ya,
      yva,
      yb,
      yvb
  );
  // Instances in generate blocks
  logic ga = 1, gva = 1, gb = 1, gvb = 0;
  G gi (
      ga,
      gva,
      gb,
      gvb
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
    `checkh(yi.u.d, 1'b1);
    `checkh(gi.g1.u.d, 1'b1);
    `checkh(gi.g2[0].u.d, 1'b0);
    `checkh(u0.d, 1'b1);
    `checkh(u1.d, 1'bz);
    ea = 0;
    eb = 1;
    xa = 0;
    xb = 1;
    ya = 0;
    yb = 1;
    e1a = 0;
    e2b = 1;
    #1;
    `checkh(u.d, 1'b0);
    `checkh(x.d, 1'b0);
    `checkh(yi.u.d, 1'b0);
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
