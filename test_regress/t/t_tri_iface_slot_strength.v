// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of different strengths of interface nets in one module, each through a path
// of instances to another interface instance, in different orders
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  tri d;
endinterface

module t;
  sif c0 ();
  sif c1 ();
  // Weak first, then strong
  assign (weak0, weak1) c0.d = 1'b1;
  assign (strong0, strong1) c0.d = 1'b0;
  // Strong first, then weak
  assign (strong0, strong1) c1.d = 1'b1;
  assign (weak0, weak1) c1.d = 1'b0;
  initial begin
    #1;
    `checkh(c0.d, 1'b0);
    `checkh(c1.d, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
