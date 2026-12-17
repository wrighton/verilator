// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force value another instance of the module writes from its own forced port, through the
// same declaration, keeps the port separate
module force_xinst_child (
    input wire [6:0] p
);
  bit go, off;
  wire [6:0] rhs;
  assign rhs = off ? 7'bz : (p + 7'h01);
  initial begin
    #1;
    if (go) force p = t.xj1.rhs;
    #2;
    if (go) release p;
  end
endmodule

// Forces to a net several instances write from their own forced ports: through an upward
// reference, an absolute one, or a shared interface port
// Each instance drives the shared net, through its force too
// verilator lint_off MULTIDRIVEN
// verilator lint_off UNOPTFLAT
interface force_xinst_rel_if;
  wire [6:0] d;
endinterface
interface force_xinst_abs_if;
  wire [6:0] d;
endinterface
interface force_xinst_ifp_if;
  wire [6:0] d;
endinterface
interface force_xinst_px_if;
  wire [6:0] d;
endinterface
// verilator lint_on UNOPTFLAT
// verilator lint_on MULTIDRIVEN

module force_xinst_rel_child (
    input wire [6:0] p
);
  bit sel;
  assign t.xr_src.d = sel ? 7'bz : (p + 7'h01);
  initial begin
    #1;
    if (sel) force p = t.xr_src.d;
    #2;
    if (sel) release p;
  end
endmodule

module force_xinst_abs_child (
    input wire [6:0] p
);
  bit sel;
  assign $root.t.xa_src.d = sel ? 7'bz : ~p;
  initial begin
    #1;
    if (sel) force p = $root.t.xa_src.d;
    #2;
    if (sel) release p;
  end
endmodule

module force_xinst_ifp_child (
    input wire [6:0] p,
    force_xinst_ifp_if s
);
  bit sel;
  assign s.d = sel ? 7'bz : ~p;
  initial begin
    #1;
    if (sel) force p = s.d;
    #2;
    if (sel) release p;
  end
endmodule

module force_xinst_proxy (
    force_xinst_px_if s
);
endmodule

module force_xinst_px_child (
    input wire [6:0] p,
    force_xinst_px_if shared
);
  force_xinst_proxy m (shared);
  bit sel;
  assign m.s.d = sel ? 7'bz : ~p;
  initial begin
    #1;
    if (sel) force p = m.s.d;
    #2;
    if (sel) release p;
  end
endmodule

module t;
  // Forced to a value another instance writes from its port, remaining separate
  logic [6:0] xj_raw = 7'h52;
  wire [6:0] xj_net;
  assign xj_net = xj_raw;
  force_xinst_child xj0 (.p(xj_net));
  force_xinst_child xj1 (.p(xj_net));
  // Forced to a net both instances write, also through an instance of their own, remaining
  // separate: collapsed, the nets would not converge
  wire [6:0] xr_net, xa_net, xi_net;
  assign xr_net = xj_raw;
  assign xa_net = xj_raw;
  assign xi_net = xj_raw;
  force_xinst_rel_if xr_src ();
  force_xinst_abs_if xa_src ();
  force_xinst_ifp_if xi_src ();
  wire [6:0] xp_net;
  assign xp_net = xj_raw;
  force_xinst_px_if xp_src ();
  force_xinst_px_child xp0 (
      .p(xp_net),
      .shared(xp_src)
  );
  force_xinst_px_child xp1 (
      .p(xp_net),
      .shared(xp_src)
  );
  force_xinst_rel_child xr0 (.p(xr_net));
  force_xinst_rel_child xr1 (.p(xr_net));
  force_xinst_abs_child xa0 (.p(xa_net));
  force_xinst_abs_child xa1 (.p(xa_net));
  force_xinst_ifp_child xi0 (
      .p(xi_net),
      .s(xi_src)
  );
  force_xinst_ifp_child xi1 (
      .p(xi_net),
      .s(xi_src)
  );
  initial begin
    xr0.sel = 1;
    xa0.sel = 1;
    xi0.sel = 1;
    xp0.sel = 1;
    #2;
    `checkh(xr_net, 7'h52);
    `checkh(xr1.p, 7'h52);
    `checkh(xa_net, 7'h52);
    `checkh(xa1.p, 7'h52);
    `checkh(xi_net, 7'h52);
    `checkh(xi1.p, 7'h52);
    `checkh(xp_net, 7'h52);
    `checkh(xp1.p, 7'h52);
  end
  initial begin
    xj0.go = 1;
    #2;
    `checkh(xj_net, 7'h52);
    `checkh(xj0.p, 7'h53);
    #2;
    `checkh(xj0.p, 7'h52);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
