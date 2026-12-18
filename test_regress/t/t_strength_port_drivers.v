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
