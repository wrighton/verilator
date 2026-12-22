// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  logic rst_n = 1;
endinterface

module t;
  // Declared in reverse order of their names, so not in the order of their names in memory
  ifc u_h ();
  ifc u_g ();
  ifc u_f ();
  ifc u_e ();
  ifc u_d ();
  ifc u_c ();
  ifc u_b ();
  ifc u_a ();

  int n = 0;
  initial begin
    fork
      forever begin
        @(negedge u_h.rst_n or negedge u_g.rst_n or negedge u_f.rst_n or negedge u_e.rst_n
          or negedge u_d.rst_n or negedge u_c.rst_n or negedge u_b.rst_n or negedge u_a.rst_n);
        ++n;
      end
    join_none
    #1 u_a.rst_n = 0;
    #1 u_h.rst_n = 0;
    #1 `checkd(n, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
