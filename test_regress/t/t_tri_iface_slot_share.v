// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets of many interface instances from one module, sharing a
// contribution slot: of instances in the module, in an instance, in an array, in the blocks of a
// generate loop; and through an absolute path to one of them, from the module's one instance,
// naming it from the module, so with those from the module, or from a module of two instances,
// naming one interface instance from both, apart from those from the module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  // Pulled up, so an undriven net reads 1; driven from both instances of mt through one path,
  // reported as multiple drivers
  /* verilator lint_off MULTIDRIVEN */
  tri1 d;
  /* verilator lint_on MULTIDRIVEN */
endinterface

module holder;
  sif u ();
endmodule

module m;
  logic [5:0] e;
  logic [5:0] v;
  sif u0 ();
  sif u1 ();
  holder h ();
  sif ua[2] ();
  for (genvar g = 0; g < 2; ++g) begin : gen
    sif u ();
    assign u.d = e[4+g] ? v[4+g] : 1'bz;
  end
  assign u0.d = e[0] ? v[0] : 1'bz;
  assign u1.d = e[1] ? v[1] : 1'bz;
  assign h.u.d = e[2] ? v[2] : 1'bz;
  assign ua[0].d = e[3] ? v[3] : 1'bz;
  // Through an absolute path to one of its own interface instances, as another driver
  assign $root.t.x.u0.d = e[5] ? ~v[5] : 1'bz;
endmodule

// Of two instances: through a local instance, and an absolute path to that of one of them, the
// same from both, as from the top
module mt;
  bit el, vl;
  sif u0 ();
  assign u0.d = el ? vl : 1'bz;
  assign $root.t.xa.u0.d = $root.t.ea ? $root.t.va : 1'bz;
endmodule

module t;
  bit ea, va;
  m x ();
  mt xa ();
  mt xb ();
  initial begin
    x.e = '0;
    x.v = '0;
    #1;
    `checkh(x.u0.d, 1'b1);
    `checkh(x.u1.d, 1'b1);
    `checkh(x.h.u.d, 1'b1);
    `checkh(x.ua[0].d, 1'b1);
    `checkh(x.gen[0].u.d, 1'b1);
    `checkh(x.gen[1].u.d, 1'b1);
    // Each driver of x alone, of each value
    for (int i = 0; i < 6; ++i) begin
      for (bit b = 0;; b = 1) begin
        x.e = 6'b1 << i;
        x.v = b ? '1 : '0;
        #1;
        if (i == 0) `checkh(x.u0.d, b)
        else if (i == 5) `checkh(x.u0.d, !b)
        else `checkh(x.u0.d, 1'b1)
        if (i == 1) `checkh(x.u1.d, b)
        else `checkh(x.u1.d, 1'b1)
        if (i == 2) `checkh(x.h.u.d, b)
        else `checkh(x.h.u.d, 1'b1)
        if (i == 3) `checkh(x.ua[0].d, b)
        else `checkh(x.ua[0].d, 1'b1)
        if (i == 4) `checkh(x.gen[0].u.d, b)
        else `checkh(x.gen[0].u.d, 1'b1)
        // The gen[1] driver shares its enable with the absolute driver of u0
        if (i == 5) `checkh(x.gen[1].u.d, b)
        else `checkh(x.gen[1].u.d, 1'b1)
        if (b) break;
      end
    end
    // The driver of u0 from the module with the one from the top, of one value
    x.e = 6'b100001;
    x.v = 6'b000001;
    #1;
    `checkh(x.u0.d, 1'b1);
    x.v = 6'b100000;
    #1;
    `checkh(x.u0.d, 1'b0);
    // Each driver of the module of two instances alone, then both
    `checkh({xa.u0.d, xb.u0.d}, 2'b11);
    xa.el = 1;
    #1;
    `checkh({xa.u0.d, xb.u0.d}, 2'b01);
    xa.el = 0;
    ea = 1;
    #1;
    `checkh({xa.u0.d, xb.u0.d}, 2'b01);
    ea = 0;
    xb.el = 1;
    #1;
    `checkh({xa.u0.d, xb.u0.d}, 2'b10);
    xb.el = 0;
    xa.el = 1;
    ea = 1;
    #1;
    `checkh({xa.u0.d, xb.u0.d}, 2'b01);
    xa.vl = 1;
    va = 1;
    #1;
    `checkh({xa.u0.d, xb.u0.d}, 2'b11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
