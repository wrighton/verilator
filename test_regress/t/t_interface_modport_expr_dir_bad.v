// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class cls;
  int v;
endclass

typedef struct packed {logic [3:0] f;} pk_t;
typedef struct {int f;} st_t;

// Writes through input modport expression ports, also of a handle in an array, and of a member
// of a struct in an array
interface ifc;
  logic [6:0] d;
  logic [6:0] e;
  logic [6:0] f;
  cls a[int];
  pk_t [1:0] g;
  st_t s[int];
  modport mp(input d, input.w(d), input.we(e), input.wf(f), input.wh(a), input.wp(g), input.ws(s));
endinterface

module writer (
    ifc.mp p
);
  task automatic set(output logic [6:0] o);
    o = 7'h15;
  endtask
  initial p.w = 7'h2a;
  assign p.we = 7'h33;
  initial set(p.wf);
  initial p.wh[1] = null;
  initial p.wp[1].f = 4'h5;
  initial p.ws[1].f = 5;
endmodule

module t;
  ifc i ();
  writer u (i);
endmodule
