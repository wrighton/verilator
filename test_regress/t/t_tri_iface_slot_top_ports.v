// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers in a module of interface nets through two interface ports bound to one
// instance, with the top module having interface ports of their names: the ports are not taken
// for the interface instances made for the top module's ports, as paths from the top; and the
// same module bound to the top module's interface ports, and a driver in the top module through
// one, writing the interface instances made for those ports
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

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

module t (
    I a,
    I b,
    input logic ea,
    va,
    eb,
    vb
);
  I u ();
  H h (
      u,
      u,
      ea,
      va,
      eb,
      vb
  );
  assign a.d = ea ? va : 1'bz;
  H h2 (
      a,
      b,
      ea,
      va,
      eb,
      vb
  );
endmodule
