// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An interface used through a virtual interface, with an upward reference by module name
// (IEEE 1800-2023 23.8) into a module of several parameterizations. IEEE 1800-2023 25.9 does
// not allow this, Verilator does when each instance reaches the same declarations.

interface ifc;
  function int get();
    return mem.blk.v;
  endfunction
  function int call();
    return blk.u_sub.f();
  endfunction
endinterface

// Bound into each memory, writing and reading it through generate blocks
interface backdoor_if;
  task write(int idx, logic [7:0] d);
    ram_top.g_cfg.g_depth.u_wrap.u_ram.m[idx] = d;
  endtask
  function logic [7:0] read(int idx);
    return ram_top.g_cfg.g_depth.u_wrap.u_ram.m[idx];
  endfunction
endinterface

module mem #(
    parameter int W = 1
);
  if (1) begin : blk
    int v = W;
    sub u_sub ();
  end
  ifc i ();
endmodule

module sub;
  int x;
  function automatic int f();
    return x + 1;
  endfunction
endmodule

module ram #(
    parameter int DEPTH = 4
);
  logic [7:0] m[DEPTH];
endmodule

module wrap #(
    parameter int DEPTH = 4
);
  ram #(DEPTH) u_ram ();
endmodule

// Different parameterizations giving the memory the same size
module qcm #(
    parameter int NUM_CQ = 4,
    parameter int ID = 0
);
  logic [NUM_CQ-1:0][7:0] flop_mem;
endmodule

interface mem_if;
  function automatic logic [7:0] rd(int i);
    return qcm.flop_mem[i];
  endfunction
endinterface

// Types from parameters, equal in both parameterizations
module typed #(
    parameter int N = 4,
    parameter int ID = 0,
    parameter type PT = int
);
  typedef logic [N-1:0] payload_t;
  typedef struct packed {logic [N+3:0] a;} st_t;
  typedef enum logic [3:0] {EA, EB} e_t;
  logic [int'(N)-1:0] c;
  logic [N-1:0] u[2];
  payload_t p;
  st_t s;
  e_t e;
  PT tp;
  logic [N+7:N] sh;
  typedef enum int {VA = N, VB} ev_t;
  ev_t ev;
endmodule

interface typed_if;
  function automatic int sizes();
    return $bits(typed.c) * 1000000 + $bits(typed.u[0]) * 100000 + $bits(typed.p) * 10000
        + $bits(typed.s) * 100 + $bits(typed.e) * 10 + $bits(typed.tp) / 32
        + ($low(typed.sh) + int'(typed.ev.first())) * 100000000;
  endfunction
endinterface

module ram_top #(
    parameter int CFG = 1,
    parameter int DEPTH = 4,
    parameter int WIDTH = 8
);
  if (CFG == 0) begin : g_other
    wrap #(16) u_wrap ();
  end
  else if (CFG == 1) begin : g_cfg
    if (DEPTH == 8) begin : g_wide
      wrap #(8) u_wrap ();
    end
    else if (DEPTH == 4) begin : g_depth
      wrap #(4) u_wrap ();
    end
  end
endmodule

module cfg_blk;
  ram_top #(.WIDTH(6)) u_mem ();
endmodule

module stats_blk;
  ram_top #(.WIDTH(7)) u_mem ();
endmodule

module t;
  mem #(.W(1)) a ();
  mem #(.W(2)) b ();
  cfg_blk u_cfg ();
  stats_blk u_stats ();
  ram_top u_top ();

  qcm #(.ID(1)) u_q1 ();
  qcm #(.ID(2)) u_q2 ();
  typed #(.ID(1)) u_t1 ();
  typed #(.ID(2)) u_t2 ();

  virtual ifc vi;
  virtual backdoor_if vb[3];
  virtual mem_if vm;
  virtual typed_if vt;

  initial begin
    vi = a.i;
    `checkh(vi.get(), 1);
    vi = b.i;
    `checkh(vi.get(), 2);
    `checkh(a.i.get(), 1);
    a.blk.u_sub.x = 10;
    b.blk.u_sub.x = 20;
    `checkh(vi.call(), 21);
    vi = a.i;
    `checkh(vi.call(), 11);
    `checkh(b.i.call(), 21);

    vb[0] = u_cfg.u_mem.backdoor;
    vb[1] = u_stats.u_mem.backdoor;
    vb[2] = u_top.backdoor;
    foreach (vb[k]) vb[k].write(1, 8'h10 + 8'(k));
    `checkh(u_cfg.u_mem.g_cfg.g_depth.u_wrap.u_ram.m[1], 8'h10);
    `checkh(u_stats.u_mem.g_cfg.g_depth.u_wrap.u_ram.m[1], 8'h11);
    `checkh(u_top.g_cfg.g_depth.u_wrap.u_ram.m[1], 8'h12);
    u_stats.u_mem.backdoor.write(2, 8'h21);
    `checkh(vb[1].read(2), 8'h21);
    `checkh(vb[0].read(1), 8'h10);
    `checkh(u_top.backdoor.read(1), 8'h12);

    u_q1.flop_mem[3] = 8'h31;
    u_q2.flop_mem[3] = 8'h32;
    vm = u_q2.qbd;
    `checkh(vm.rd(3), 8'h32);
    vm = u_q1.qbd;
    `checkh(vm.rd(3), 8'h31);

    vt = u_t2.tbd;
    `checkh(vt.sizes(), 804440841);
    `checkh(u_t1.tbd.sizes(), 804440841);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

bind ram_top backdoor_if backdoor ();
bind qcm mem_if qbd ();
bind typed typed_if tbd ();
