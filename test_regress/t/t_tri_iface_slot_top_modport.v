// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets through absolute paths down from the top, from a module with
// a modport port named like the top module: the paths name no port of the module (IEEE 1800-2023
// 23.6). Known deviation: rejected as before, not as IEEE requires; a guard against the internal
// error the paths once met
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface I;
  tri d;
  modport mp(inout d);
endinterface

module H (
    I.mp t,
    input logic [1:0] e,
    v
);
  assign $root.t.m.u.d = e[0] ? v[0] : 1'bz;
  assign $root.t.m.w.d = e[1] ? v[1] : 1'bz;
endmodule

module Mid (
    input logic [1:0] e,
    v
);
  I u ();
  I w ();
  I p ();
  H h (
      p,
      e,
      v
  );
endmodule

module t;
  logic [1:0] e = 3, v = 2'b01;
  Mid m (
      e,
      v
  );
endmodule
