// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The virtual interfaces have initial values, and members of them are assigned in two processes
// verilator lint_off MULTIDRIVEN

interface Iface;
  int a;
  int b;
  int c;
endinterface

module t;
  Iface i0 ();
  Iface i1 ();
  Iface i2 ();
  virtual Iface ok = i0;
  virtual Iface bad = i1;
  virtual Iface bad_other = i2;
  int other;

  // Not a cycle
  always_comb ok.b = ok.a + 1;
  always_comb ok.c = ok.b + 1;
  // A cycle through two members
  always_comb bad.b = bad.c + 1;
  always_comb bad.c = bad.b + 1;
  // A cycle through a member and a variable
  always_comb other = bad_other.a + 1;
  always_comb bad_other.a = other;
endmodule
