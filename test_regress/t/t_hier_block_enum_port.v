// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Enum items read through interface ports inside hierarchical blocks

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc #(
    parameter int P = 1
);
  typedef enum logic [3:0] {E_P = 4'(P)} e_t;
endinterface

// Port named like an instance above the hierarchical blocks
module reader #(
    parameter int EXP = 0
) (
    ifc i
);
  initial `checkd(int'(i.E_P), EXP);
endmodule

// Port named like nothing above
module reader_j #(
    parameter int EXP = 0
) (
    ifc j
);
  initial `checkd(int'(j.E_P), EXP);
endmodule

module hb #(
    parameter int P = 1
);
  /*verilator hier_block*/
  ifc #(P + 4) x ();
  reader #(.EXP(P + 4)) r (.i(x));
  reader_j #(.EXP(P + 4)) rj (.j(x));
endmodule

module hb_plain;
  /*verilator hier_block*/
  ifc #(9) y ();
  reader #(.EXP(9)) r (.i(y));
  reader_j #(.EXP(9)) rj (.j(y));
endmodule

module t;
  ifc #(3) i ();
  hb #(1) h1 ();
  hb #(2) h2 ();
  hb_plain hp ();
  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
