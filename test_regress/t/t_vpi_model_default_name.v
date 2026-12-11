// DESCRIPTION: Verilator: VPI names of objects in a model with the default name
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

int unit_value  /*verilator public_flat_rw*/ = 313;

package pkg;
  int package_value  /*verilator public_flat_rw*/ = 414;
endpackage

interface ifc;
  int v  /*verilator public_flat_rw*/ = 7;
  modport mp(input v);
endinterface

typedef struct packed {
  logic [6:0] hi;
  logic [6:0] lo;
} pair_t;

module t (
    input logic [6:0] in  /*verilator public_flat_rw*/,
    input pair_t pa[2:1]  /*verilator public_flat_rw*/
);
  typedef struct {
    logic [6:0] arr[2:1];
  } s_t;
  s_t s  /*verilator public_flat_rw*/;
  s_t sa[2:1]  /*verilator public_flat_rw*/;
  pair_t fp  /*verilator public_flat_rw*/  /*verilator forceable*/;
  int used  /*verilator public_flat_rw*/;
  logic [7:0] mem[3:1]  /*verilator public_flat_rw*/;
  initial begin
    mem[2] = 8'h22;
    s.arr[1] = 7'h15;
    sa[1].arr[2] = 7'h13;
    used = unit_value + pkg::package_value;
  end
  ifc bus ();
  sub u_sub (
      .p(bus),
      .pm(bus)
  );
endmodule

module sub (
    ifc p,
    ifc.mp pm
);
  parameter int P  /*verilator public_flat_rd*/ = 5;
  logic [14:0] x_q  /*verilator public_flat_rw*/ = 15'h1234;
endmodule
