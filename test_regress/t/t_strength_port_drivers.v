// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  // verilator lint_off MULTIDRIVEN
  wire w2, wa, wx;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_weak (
    output wire d,
    input logic a
);
  assign (weak0, weak1) d = a;
endmodule
module drv_pull (
    output wire d,
    input logic a
);
  assign (pull0, pull1) d = a;
endmodule
module drv_strong (
    output wire d,
    input logic a
);
  assign d = a;
endmodule
module drv_weak0_pull1 (
    output wire d,
    input logic a
);
  assign (weak0, pull1) d = a;
endmodule
module drv_gate_pull0_weak1 (
    output wire d,
    input logic a
);
  buf (pull0, weak1) b (d, a);
endmodule
module drv_xref_weak0_pull1 (
    ifc i,
    input logic a
);
  assign (weak0, pull1) i.wa = a;
endmodule
module drv_xref_weak (
    ifc i,
    input logic a
);
  assign (weak0, weak1) i.wx = a;
endmodule
module drv_pull0_weak1 (
    output wire d,
    input logic a
);
  assign (pull0, weak1) d = a;
endmodule
module drv_pull0_weak1_b (
    output wire d,
    input logic a
);
  assign (pull0, weak1) d = a;
endmodule
module drv_gate_strong0_weak1 (
    output wire d,
    input logic a
);
  buf (strong0, weak1) b (d, a);
endmodule
module drv_weak0_highz1 (
    output wire d,
    input logic a
);
  assign (weak0, highz1) d = a;
endmodule
// Drives its output with two strengths, the stronger deciding its value
module drv_weak_pull (
    output wire d,
    input logic a,
    input logic b
);
  assign (weak0, weak1) d = a;
  assign (pull0, pull1) d = b;
endmodule
module drv_weak_b (
    output wire d,
    input logic a
);
  assign (weak0, weak1) d = a;
endmodule
module drv_gate_weak0_strong1 (
    output wire d,
    input logic a
);
  bufif1 (weak0, strong1) b (d, a, 1'b1);
endmodule
interface ifc_pl;
  // verilator lint_off MULTIDRIVEN
  tri0 p0, p1s;
  tri1 p1;
  // verilator lint_on MULTIDRIVEN
endinterface
// Pass on the output of an instance
module wrp_pull0_weak1 (
    output wire d,
    input logic a
);
  drv_pull0_weak1 u (
      d,
      a
  );
endmodule
module wrp_weak0_pull1 (
    output wire d,
    input logic a
);
  drv_weak0_pull1 u (
      d,
      a
  );
endmodule
interface ifc_nst;
  // verilator lint_off MULTIDRIVEN
  wire n0, n1, n2;
  tri1 t1;
  // verilator lint_on MULTIDRIVEN
endinterface
module hub_tri1 (
    ifc_nst i
);
  logic a1 = 1'b1;
  logic a0 = 1'b0;
  drv_gate_strong0_weak1 u_g (
      i.t1,
      a1
  );
  drv_weak0_highz1 u_z (
      i.t1,
      a0
  );
endmodule

module t;
  // Values of a weak (or pull) and a strong driver, each the opposite of the other
  logic aw = 1'b1;
  logic as = 1'b0;

  // verilator lint_off MULTIDRIVEN
  // Test: nets of a module driven by outputs of instances with strengths and by an assignment
  wire n_pin_assign;
  drv_weak u_pa (
      n_pin_assign,
      aw
  );
  assign n_pin_assign = as;
  wire n_strong_weak;
  drv_strong u_sw_s (
      n_strong_weak,
      as
  );
  drv_weak u_sw_w (
      n_strong_weak,
      aw
  );
  wire n_weak_strong;
  drv_weak u_ws_w (
      n_weak_strong,
      aw
  );
  drv_strong u_ws_s (
      n_weak_strong,
      as
  );
  wire n_uneq;
  drv_weak0_pull1 u_uq (
      n_uneq,
      aw
  );
  assign n_uneq = as;
  wire n_three;
  drv_weak0_pull1 u_t0 (
      n_three,
      as
  );
  drv_weak0_pull1 u_t1 (
      n_three,
      aw
  );
  drv_weak0_pull1 u_t2 (
      n_three,
      as
  );
  wire n_pull_weak;
  drv_pull u_pw_p (
      n_pull_weak,
      as
  );
  assign (weak0, weak1) n_pull_weak = aw;

  // Test: nets of an interface driven so through references
  ifc u ();
  ifc u_uneq ();
  ifc u_xuq ();
  assign (weak0, pull1) u_xuq.wa = aw;
  drv_xref_weak0_pull1 u_xq1 (
      u_xuq,
      as
  );
  drv_weak0_pull1 u_iuq (
      u_uneq.w2,
      aw
  );
  assign u_uneq.w2 = as;
  drv_gate_pull0_weak1 u_iug (
      u_uneq.wa,
      aw
  );
  drv_strong u_ius (
      u_uneq.wa,
      as
  );
  drv_weak u_i2_w (
      u.w2,
      aw
  );
  drv_strong u_i2_s (
      u.w2,
      as
  );
  drv_weak u_ia_w (
      u.wa,
      aw
  );
  assign u.wa = as;
  drv_xref_weak u_ix_w (
      u,
      aw
  );
  drv_strong u_ix_s (
      u.wx,
      as
  );

  // verilator lint_on MULTIDRIVEN

  // Test: outputs of instances a module passes on, against outputs of the same module or of
  // another, of a local net, and of a tri1 interface net through a reference
  ifc_nst u_nst ();
  logic v1 = 1'b1;
  logic v0 = 1'b0;
  wrp_pull0_weak1 u_nw (
      u_nst.n0,
      v1
  );
  drv_pull0_weak1 u_nd (
      u_nst.n0,
      v0
  );
  wrp_pull0_weak1 u_nw_b (
      u_nst.n1,
      v1
  );
  drv_pull0_weak1_b u_nd_b (
      u_nst.n1,
      v0
  );
  tri n_nst;
  wrp_weak0_pull1 u_nl (
      n_nst,
      v1
  );
  drv_weak u_nl_w (
      n_nst,
      v1
  );
  assign n_nst = v0;
  hub_tri1 u_hub (u_nst);
  // Test: an output driven with two strengths, against a strong driver
  drv_weak_pull u_wp (
      u_nst.n2,
      v0,
      v1
  );
  drv_strong u_wp_s (
      u_nst.n2,
      v0
  );
  // Test: the pull of a net beating weak drivers of both values, and a strong driver beating a
  // weak one on a pulled net
  ifc_pl u_pl ();
  drv_gate_weak0_strong1 u_plg (
      u_pl.p0,
      v0
  );
  assign (highz0, weak1) u_pl.p0 = v1;
  drv_weak u_plw0 (
      u_pl.p1,
      v0
  );
  drv_weak_b u_plw1 (
      u_pl.p1,
      v1
  );
  drv_strong u_pls (
      u_pl.p1s,
      v1
  );
  drv_weak u_plw (
      u_pl.p1s,
      v0
  );
  initial begin
    #1;
    `checkh(u_pl.p0, 1'b0);
    `checkh(u_pl.p1, 1'b1);
    `checkh(u_pl.p1s, 1'b1);
  end

  initial begin
    #1;
    `checkh(u_nst.n0, 1'b0);
    `checkh(u_nst.n1, 1'b0);
    `checkh(n_nst, 1'b0);
    `checkh(u_nst.t1, 1'b1);
    `checkh(u_nst.n2, 1'b0);
  end

  initial begin
    repeat (2) begin
      #1;
      `checkh(n_pin_assign, as);
      `checkh(n_strong_weak, as);
      `checkh(n_weak_strong, as);
      `checkh(n_pull_weak, as);
      `checkh(n_uneq, as);
      // Of drivers of weak 0s and pull 1s, the 1s
      `checkh(n_three, 1'b1);
      `checkh(u_xuq.wa, 1'b1);
      `checkh(u_uneq.w2, as);
      `checkh(u_uneq.wa, as);
      `checkh(u.w2, as);
      `checkh(u.wa, as);
      `checkh(u.wx, as);
      aw = ~aw;
      as = ~as;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
