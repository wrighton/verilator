// DESCRIPTION: Verilator: Class property reads in continuous assignments
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface sig_if;
  logic [31:0] sig;
endinterface

module t;
  class C;
    int n;
    int q[$];
    static int shared_value = 1;
  endclass

  C c = new;
  wire [31:0] a;
  assign a = c.n;
  wire [31:0] b = c.q.size();

  // A nested access path is reported once
  class D;
    C c = new;
  endclass
  D d = new;
  wire [31:0] nested = d.c.n;

  // A property read selecting a handle is reported with the property of that handle
  C handles[2];
  wire [31:0] selected = handles[c.n[0]].n;

  // A reference after lint_on within the source is reported
  wire [31:0] k;
  /* verilator lint_off CLASSCONT */
  assign k =
      /* verilator lint_on CLASSCONT */
      c.n;

  // A reference after lint_off within the source is not reported
  wire [31:0] l;
  assign l =
      /* verilator lint_off CLASSCONT */
      c.n;
  /* verilator lint_on CLASSCONT */

  // Virtual interface signals are not class properties
  sig_if i_sig_if ();
  virtual sig_if vif = i_sig_if;
  wire [31:0] from_vif = vif.sig;

  // Static properties, standalone queue methods and procedural reads are not diagnosed.
  int q[$];
  wire [31:0] c_static = c.shared_value;
  wire [31:0] q_size = q.size();
  int snapshot = c.n;
  initial snapshot = c.q.size();
endmodule
