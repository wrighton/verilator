// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Interfaces used as virtual interfaces, with references outside them (IEEE 1800-2023 25.9)
// that reach different declarations from the same-named generate blocks of each instance

module core #(
    parameter int W = 7,
    parameter int P = 101,
    parameter int C = 110
);
  logic [W-1:0] marker;
  function automatic int cv();
    return C;
  endfunction
endmodule

module core_a;
  int s;
endmodule

module core_b;
  byte s;
endmodule

interface bits_if;
  function automatic int rd();
    return $bits(host.g.u_core.marker);
  endfunction
endinterface

interface param_if;
  function automatic int rd();
    return host.g.u_core.P;
  endfunction
endinterface

interface func_if;
  function automatic int rd();
    return host.g.u_core.cv();
  endfunction
endinterface

interface rel_if;
  int s_bits = $bits(u_alt.s);
endinterface

// Bound into instances where a parameter gives the memory different sizes
module qcm #(
    parameter int NUM_CQ = 4
);
  logic [NUM_CQ-1:0][7:0] flop_mem;
endmodule

interface mem_if;
  function automatic logic [7:0] rd(int i);
    return qcm.flop_mem[i];
  endfunction
endinterface

// Types from parameters, different in the two parameterizations
module typed #(
    parameter int N = 4,
    parameter type PT = int
);
  typedef logic [N-1:0] payload_t;
  typedef struct packed {logic [N-1:0] a;} st_t;
  typedef enum logic [N-1:0] {EA, EB} e_t;
  logic [int'(N)-1:0] c;
  logic [N-1:0] u[2];
  payload_t p;
  st_t s;
  e_t e;
  PT tp;
  localparam PT PV = '1;
  logic [N+7:N] sh;
  logic [N > 5 ? 0 : 7 : N > 5 ? 7 : 0] dir;
  typedef enum int {VA = N, VB} ev_t;
  ev_t ev;
  int aa[logic [N-1:0]];
  int qb[$:N];
  if (N > 5) begin : qg
    int q[$];
  end
  else begin : qg
    int q[$:0];
  end
endmodule

interface typed_if;
  function automatic int rd();
    return $bits(typed.c) + $bits(typed.u[0]) + $bits(typed.p) + $bits(typed.s) + $bits(typed.e)
        + $bits(typed.tp) + int'(typed.PV > 64'sd0) + $low(typed.sh) + int'(typed.dir[0])
        + int'(typed.ev.first()) + typed.aa.num() + typed.qb.size()
        + typed.qg.q.size();
  endfunction
endinterface

module host #(
    parameter int S = 1
);
  if (S == 1) begin : g
    core #(.W(7), .P(101), .C(110)) u_core ();
    core_a u_alt ();
    bits_if b ();
    param_if p ();
    func_if f ();
    rel_if r ();
  end
  else begin : g
    core #(.W(17), .P(201), .C(210)) u_core ();
    core_b u_alt ();
    bits_if b ();
    param_if p ();
    func_if f ();
    rel_if r ();
  end
endmodule

module t;
  host #(1) h1 ();
  host #(2) h2 ();
  virtual bits_if vb;
  virtual param_if vp;
  virtual func_if vf;
  virtual rel_if vr;
  qcm #(4) u_rcm ();
  qcm #(2) u_tcm ();
  virtual mem_if vm;
  typed #(.N(4), .PT(int)) u_ta ();
  typed #(.N(7), .PT(bit [31:0])) u_tb ();
  virtual typed_if vt;
endmodule

bind qcm mem_if backdoor ();
bind typed typed_if tbd ();
