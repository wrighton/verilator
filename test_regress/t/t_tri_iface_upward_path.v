// DESCRIPTION: Verilator: Verilog Test module
//
// A tristate driver of an interface net through an upward path, in a module with instances
// along a path of the names of the instances above it, instantiated under two instances
// of the module the path names
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  tri1 d;
endinterface

module y;
  sif a ();
endmodule

module x;
  y u ();
endmodule

// Its instances t.u.a spell the path of the interface instance it drives from the top
module ch;
  bit en, v;
  x t ();
  assign mid.a.d = en ? v : 1'bz;
endmodule

module mid;
  sif a ();
  ch c ();
endmodule

module t;
  mid u ();
  // Another instance, so instances of ch find different interface instances
  mid u2 ();
  initial begin
    #1;
    `checkh(u.a.d, 1'b1);
    `checkh(u.c.t.u.a.d, 1'b1);
    u.c.en = 1;
    u.c.v = 0;
    #1;
    `checkh(u.a.d, 1'b0);
    `checkh(u.c.t.u.a.d, 1'b1);
    `checkh(u2.a.d, 1'b1);
    u2.c.en = 1;
    u2.c.v = 0;
    u.c.v = 1;
    #1;
    `checkh(u.a.d, 1'b1);
    `checkh(u2.a.d, 1'b0);
    u2.c.en = 0;
    u.c.v = 0;
    u.c.v = 1;
    #1;
    `checkh(u.a.d, 1'b1);
    u.c.en = 0;
    u.c.v = 0;
    #1;
    `checkh(u.a.d, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
