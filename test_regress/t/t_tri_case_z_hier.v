// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Case statements on variables of another module compare z as in their own module
// (IEEE 1800-2023 12.5)

module drv (
    output logic [3:0] o,
    input logic oe
);
  assign o = oe ? 4'b0101 : 4'bzzzz;
endmodule

// Pulls one bit, leaving the other high impedance
module pull_part (
    output wire [1:0] o
);
  pullup pu0 (o[0]);
endmodule

module m;
  logic [3:0] v_plain;  // Never high impedance
  logic [3:0] v_z;  // Procedurally high impedance
  logic [3:0] v_cell;  // Output of a tristate instance
  logic oe;
  drv u_drv (
      .o(v_cell),
      .oe(oe)
  );
  initial begin
    v_plain = 4'b0000;
    v_z = 4'bzzzz;
    oe = 1'b0;
    #2;
    v_z = 4'b0000;
    oe = 1'b1;
  end
endmodule

// A sibling of the module, by a path from the top
module peer;
  int r;
  initial begin
    #1;
    case (t.u.v_z)
      4'bzzzz: r = 1;
      default: r = 2;
    endcase
    `checkd(r, 1);
    #2;
    case (t.u.v_z)
      4'bzzzz: r = 1;
      default: r = 2;
    endcase
    `checkd(r, 2);
  end
endmodule

module t;
  m u ();
  peer p ();
  int r_plain, r_z, r_nz, r_cell, r_pp;
  wire [1:0] pp;  // A cell's port, one bit pulled in the cell
  pull_part u_pp (.o(pp));

  // verilog_format: off
`define CASES \
    case (u.v_plain) \
      4'bzzzz: r_plain = 1; \
      4'b0000: r_plain = 2; \
      default: r_plain = 3; \
    endcase \
    case (u.v_z) \
      4'b0000: r_z = 2; \
      4'bzzzz: r_z = 1; \
      default: r_z = 3; \
    endcase \
    case (u.v_z) \
      4'b0000: r_nz = 1; \
      default: r_nz = 2; \
    endcase \
    casez (u.v_cell) \
      4'b1???: r_cell = 1; \
      4'b0101: r_cell = 2; \
      default: r_cell = 3; \
    endcase
  // verilog_format: on

  initial begin
    #1;
    case (pp)
      2'b01: r_pp = 1;
      2'bz1: r_pp = 2;
      default: r_pp = 3;
    endcase
    `checkd(r_pp, 2);
    `CASES
    `checkd(r_plain, 2);
    `checkd(r_z, 1);
    `checkd(r_nz, 2);
    `checkd(r_cell, 1);
    #2;
    `CASES
    `checkd(r_plain, 2);
    `checkd(r_z, 2);
    `checkd(r_nz, 1);
    `checkd(r_cell, 2);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
