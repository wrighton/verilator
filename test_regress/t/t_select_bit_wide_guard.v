// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // A bit of a wide vector written at a 64-bit position out of range, checked with wide
  // arithmetic, so the C++ compiler sees a constant position the check excludes
  // verilator lint_off ASCRANGE
  bit [-5:125] v;
  bit [-5:59] u;
  // verilator lint_on ASCRANGE
  logic [130:0] l;
  bit [130:0] d;
  bit [255:0] w;  // Its position never addresses past its words
  longint unsigned ku;
  int ki;

  initial begin
    ku = 64'd200;
    ki = 300;
    v = '1;
    l = '1;
    d = '1;
    u = '1;
    w = '1;
    // verilator lint_off WIDTHTRUNC
    v[ku] = 1'b0;
    l[ki] = 1'b0;
    d[ku] = 1'b0;
    u[ku] = 1'b0;
    w[ku + 64'd100] = 1'b0;
    `checkh(v, '1);
    `checkh(l, '1);
    `checkh(d, '1);
    `checkh(u, '1);
    `checkh(w, '1);
    ku = 64'd3;
    v[ku] = 1'b0;
    u[ku] = 1'b0;
    w[ku] = 1'b0;
    // verilator lint_on WIDTHTRUNC
    `checkh(v, ~(131'b1 << 122));
    `checkh(u, ~(65'b1 << 56));
    `checkh(w, ~(256'b1 << 3));
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
