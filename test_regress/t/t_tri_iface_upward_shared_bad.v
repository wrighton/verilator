// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of an interface net through an upward path from two instances of a module
// that find the same interface instance
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface sif;
  tri1 d;
endinterface

module drv;
  bit en, v;
  assign mid.a.d = en ? v : 1'bz;
endmodule

module mid;
  sif a ();
  drv d1 ();
  drv d2 ();
endmodule

module t;
  mid u ();
endmodule
